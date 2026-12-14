package org.macrotracker.macro_tracker

import java.io.Closeable
import java.io.EOFException
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import java.net.URL
import java.net.SocketTimeoutException
import java.util.concurrent.Callable
import java.util.concurrent.ExecutionException
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

internal class UpdateHttpResponse(
    val code: Int, val location: String?, val contentLength: Long?, val body: InputStream,
    private val closeAction: () -> Unit
) : Closeable {
    override fun close() = closeAction()
}

/** A minimal anonymous HTTPS GET: no shared cookie jar, authenticator, or automatic redirects. */
internal object UpdateHttp {
    private const val MAX_LINE = 8192
    private const val MAX_HEADERS = 32768

    private fun line(input: InputStream, max: Int = MAX_LINE): String {
        val bytes = ArrayList<Byte>()
        while (bytes.size <= max) {
            val c = input.read()
            if (c < 0) throw EOFException("Incomplete HTTP line")
            if (c == 13) {
                if (input.read() != 10) throw SecurityException("Invalid HTTP line")
                return bytes.toByteArray().toString(Charsets.ISO_8859_1)
            }
            if (c == 10 || c == 0) throw SecurityException("Invalid HTTP line")
            bytes.add(c.toByte())
        }
        throw SecurityException("HTTP line too large")
    }

    fun parseResponse(input: InputStream, close: () -> Unit): UpdateHttpResponse {
        val status = line(input)
        if (!Regex("HTTP/1\\.[01] [0-9]{3}(?: .*)?").matches(status)) throw SecurityException("Invalid HTTP status")
        val code = status.substring(9, 12).toInt()
        val headers = mutableMapOf<String, String>()
        var total = status.length + 2
        while (true) {
            val h = line(input)
            total += h.length + 2
            if (total > MAX_HEADERS) throw SecurityException("HTTP headers too large")
            if (h.isEmpty()) break
            val colon = h.indexOf(':')
            if (colon <= 0) throw SecurityException("Invalid HTTP header")
            val key = h.substring(0, colon).lowercase(java.util.Locale.ROOT)
            if (!Regex("[a-z0-9!#$%&'*+.^_`|~-]+").matches(key)) throw SecurityException("Invalid HTTP header")
            val value = h.substring(colon + 1).trim()
            if (key in listOf("content-length", "transfer-encoding", "location", "content-encoding")) {
                if (headers.put(key, value) != null) throw SecurityException("Duplicate HTTP header")
            }
        }
        val encoding = headers["transfer-encoding"]
        val lengthText = headers["content-length"]
        if (encoding != null && lengthText != null) throw SecurityException("Ambiguous HTTP length")
        val contentEncoding = headers["content-encoding"]
        if (contentEncoding != null && !contentEncoding.equals("identity", true)) throw SecurityException("Encoded response")
        val length = if (lengthText != null) {
            if (!Regex("[0-9]+").matches(lengthText)) throw SecurityException("Invalid content length")
            lengthText.toLongOrNull() ?: throw SecurityException("Invalid content length")
        } else null
        val body = when {
            encoding != null && encoding.equals("chunked", true) -> ChunkedInput(input)
            encoding != null -> throw SecurityException("Unsupported transfer encoding")
            length != null -> FixedInput(input, length)
            else -> input
        }
        return UpdateHttpResponse(code, headers["location"], length, body, close)
    }

    fun open(url: URL): UpdateHttpResponse {
        if (!UpdateSecurity.validRedirect(url.toExternalForm())) throw SecurityException("Untrusted URL")
        val uri = url.toURI()
        val host = uri.host
        val path = (uri.rawPath?.takeIf { it.isNotEmpty() } ?: "/") + (uri.rawQuery?.let { "?$it" } ?: "")
        if (path.any { it.code !in 33..126 }) throw SecurityException("Invalid request path")
        val raw = Socket()
        DownloadDeadline.current.get()?.register(raw)
        var tls: SSLSocket? = null
        try {
            raw.connect(InetSocketAddress(host, 443), 15000)
            raw.soTimeout = 30000
            tls = (SSLSocketFactory.getDefault() as SSLSocketFactory).createSocket(raw, host, 443, true) as SSLSocket
            val params = tls.sslParameters
            params.endpointIdentificationAlgorithm = "HTTPS"
            tls.sslParameters = params
            tls.startHandshake()
            tls.outputStream.write("GET $path HTTP/1.1\r\nHost: $host\r\nAccept: application/octet-stream\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n".toByteArray(Charsets.US_ASCII))
            tls.outputStream.flush()
            val socket = tls
            val source = DownloadDeadline.current.get()?.input(socket.inputStream) ?: socket.inputStream
            return parseResponse(source) { socket.close() }
        } catch (e: Exception) {
            try { tls?.close() ?: raw.close() } catch (_: Exception) { }
            throw e
        }
    }

    private class FixedInput(private val input: InputStream, private var remaining: Long) : InputStream() {
        override fun read(): Int {
            if (remaining == 0L) return -1
            val value = input.read()
            if (value < 0) throw EOFException("Short HTTP body")
            remaining--
            return value
        }
        override fun read(b: ByteArray, off: Int, len: Int): Int {
            if (len == 0) return 0
            if (remaining == 0L) return -1
            val n = input.read(b, off, minOf(len.toLong(), remaining).toInt())
            if (n < 0) throw EOFException("Short HTTP body")
            remaining -= n
            return n
        }
    }

    private class ChunkedInput(private val input: InputStream) : InputStream() {
        private var remaining = 0L
        private var ended = false
        private var needsEnd = false
        private fun nextChunk() {
            if (needsEnd && (input.read() != 13 || input.read() != 10)) throw SecurityException("Invalid chunk ending")
            val size = line(input).substringBefore(';')
            if (!Regex("[0-9a-fA-F]{1,16}").matches(size)) throw SecurityException("Invalid chunk size")
            remaining = size.toLongOrNull(16) ?: throw SecurityException("Invalid chunk size")
            if (remaining < 0) throw SecurityException("Invalid chunk size")
            needsEnd = remaining > 0
            if (remaining == 0L) {
                var total = 0
                while (true) {
                    val trailer = line(input)
                    total += trailer.length + 2
                    if (total > MAX_HEADERS) throw SecurityException("Trailers too large")
                    if (trailer.isEmpty()) break
                }
                ended = true
            }
        }
        override fun read(): Int {
            val one = ByteArray(1)
            return if (read(one, 0, 1) < 0) -1 else one[0].toInt() and 0xff
        }
        override fun read(b: ByteArray, off: Int, len: Int): Int {
            if (len == 0) return 0
            if (ended) return -1
            if (remaining == 0L) nextChunk()
            if (ended) return -1
            val n = input.read(b, off, minOf(len.toLong(), remaining).toInt())
            if (n < 0) throw EOFException("Short chunk")
            remaining -= n
            return n
        }
    }
}

// A stuck DNS resolver may ignore interruption. One process-wide executor and
// one queued task bound that damage: retries cannot leak a thread per attempt.
// Socket closure interrupts connect, TLS and body reads.
private class DownloadDeadline(private val timeoutNanos: Long, private val nanoTime: () -> Long) {
    private val started = nanoTime()
    companion object {
        val current = ThreadLocal<DownloadDeadline>()
        val executor = ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS, ArrayBlockingQueue(1), { task ->
            Thread(task, "update-network").apply { isDaemon = true }
        })
    }
    private val cancelled = AtomicBoolean(false)
    private var socket: Socket? = null
    @Synchronized fun register(value: Socket) {
        if (cancelled.get()) { value.close(); throw SocketTimeoutException("Update timed out") }
        socket = value
    }
    @Synchronized fun cancel() {
        cancelled.set(true)
        try { socket?.close() } catch (_: Exception) { }
    }
    fun check() {
        if (cancelled.get() || nanoTime() - started >= timeoutNanos) throw SocketTimeoutException("Update timed out")
    }
    fun input(delegate: InputStream): InputStream = object : InputStream() {
        override fun read(): Int { check(); val n = delegate.read(); check(); return n }
        override fun read(b: ByteArray, off: Int, len: Int): Int {
            check(); val n = delegate.read(b, off, len); check(); return n
        }
    }
}

internal class UpdateDownloader(private val totalTimeoutMillis: Long = 15 * 60 * 1000L,
                                private val nanoTime: () -> Long = System::nanoTime,
                                private val open: (URL) -> UpdateHttpResponse = UpdateHttp::open) {
    /** Compatibility entry point; the new handoff uses the already-exclusive stream overload. */
    fun download(request: UpdateRequest, partial: File) {
        try {
            if (partial.exists() && !partial.delete()) throw SecurityException("Cannot clear partial")
            FileOutputStream(partial).use { download(request, it) }
        } catch (e: Exception) {
            partial.delete()
            throw e
        }
    }

    /** Never opens, closes, unlinks, or replaces the caller's descriptor. */
    fun download(request: UpdateRequest, output: OutputStream) {
        require(totalTimeoutMillis > 0)
        val deadline = DownloadDeadline(TimeUnit.MILLISECONDS.toNanos(totalTimeoutMillis), nanoTime)
        val guarded = object : OutputStream() {
            override fun write(b: Int) { deadline.check(); output.write(b) }
            override fun write(b: ByteArray, off: Int, len: Int) { deadline.check(); output.write(b, off, len) }
        }
        val future = try {
            DownloadDeadline.executor.submit(Callable {
                DownloadDeadline.current.set(deadline)
                try { downloadBody(request, guarded, deadline) }
                finally { DownloadDeadline.current.remove() }
            })
        } catch (e: RejectedExecutionException) {
            throw java.io.IOException("Update network worker unavailable", e)
        }
        try {
            future.get(totalTimeoutMillis, TimeUnit.MILLISECONDS)
        } catch (e: TimeoutException) {
            deadline.cancel()
            future.cancel(true)
            DownloadDeadline.executor.purge()
            throw SocketTimeoutException("Update download exceeded total deadline")
        } catch (e: InterruptedException) {
            deadline.cancel()
            future.cancel(true)
            DownloadDeadline.executor.purge()
            Thread.currentThread().interrupt()
            throw java.io.IOException("Update download interrupted", e)
        } catch (e: ExecutionException) {
            val cause = e.cause
            if (cause is Exception) throw cause
            throw java.io.IOException("Update download failed", cause)
        }
    }

    private fun downloadBody(request: UpdateRequest, output: OutputStream, deadline: DownloadDeadline) {
        var uri = URI(request.url)
        var redirects = 0
        while (true) {
            deadline.check()
            if (!UpdateSecurity.validRedirect(uri.toString())) throw SecurityException("Untrusted redirect")
            open(uri.toURL()).use { response ->
                deadline.check()
                if (response.code in listOf(301, 302, 303, 307, 308)) {
                    if (redirects++ >= 5) throw SecurityException("Too many redirects")
                    val location = response.location ?: throw SecurityException("Missing redirect")
                    uri = uri.resolve(location)
                } else {
                    if (response.code != 200) throw SecurityException("HTTP request failed")
                    if (response.contentLength != null && response.contentLength != request.sizeBytes) throw SecurityException("Size mismatch")
                    UpdateSecurity.copyVerified(deadline.input(response.body), output, request.sizeBytes, request.sha256)
                    return
                }
            }
        }
    }
}
