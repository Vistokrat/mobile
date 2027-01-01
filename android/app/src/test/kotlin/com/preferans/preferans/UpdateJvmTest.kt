package com.preferans.preferans

import java.io.ByteArrayInputStream
import java.io.File
import java.net.URI
import java.net.URL
import java.net.URLStreamHandler
import java.security.MessageDigest
import java.security.cert.Certificate
import javax.net.ssl.HttpsURLConnection

// Standalone JVM test. Compile with UpdateStatus.kt and UpdateDownload.kt, then run
// UpdateJvmTestKt <arm64-v8a release.apk> <x86_64 release.apk> <temporary directory>.
fun main(args: Array<String>) {
    check(splitAbi(File(args[0])) == "arm64-v8a")
    check(splitAbi(File(args[1])) == "x86_64")
    val bytes = "apk".toByteArray()
    val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    val raw = """
        {"schema":1,"latest":"0.1.16","build":33,"minimum":33,"maintenance":false,"apks":{
          "arm64-v8a":{"sha256":"$hash","bytes":3,"versionCode":2033},
          "x86_64":{"versionCode":4033,"bytes":3,"sha256":"$hash"}}}
    """.trimIndent()
    val status = UpdateStatus.parse(raw.toByteArray())
    val required = status.check(32, "0.1.15-local", 2032L, "arm64-v8a")
    check(required == mapOf("latest" to "0.1.16", "build" to 33, "minimum" to 33, "current" to 32,
        "available" to true, "required" to true, "maintenance" to false))
    check(status.check(33, "0.1.16-local", 4033L, "x86_64")["available"] == false)
    check(status.check(34, "0.1.17-local", 4034L, "x86_64")["required"] == false)
    val optional = UpdateStatus.parse(raw.replace("\"minimum\":33", "\"minimum\":32")
        .replace("false", "true").toByteArray()).check(32, "0.1.15-local", 4032L, "x86_64")
    check(optional["available"] == true && optional["required"] == false && optional["maintenance"] == true)
    check(status.apkUrl("arm64-v8a") ==
        "https://github.com/Vistokrat/mobile/releases/download/v0.1.16%2B33/Vistokrat-0.1.16-local-33-arm64-v8a.apk")
    reject("unsupported") { status.check(32, "0.1.15", 2032L, "arm64-v8a") }
    reject("unsupported") { status.check(32, "0.1.15-local", 2032L, "unknown") }
    reject("untrusted") { status.check(32, "0.1.15-local", 4032L, "arm64-v8a") }
    reject("untrusted") { status.check(32, "0.1.17-local", 2032L, "arm64-v8a") }
    reject("untrusted") { status.check(32, "0.1.15-local", 2033L, "arm64-v8a") }
    for (malformed in listOf(
        "", "$raw {}", " ".repeat(MAX_STATUS_BYTES) + raw,
        raw.replace("0.1.16", "../file"), raw.replace("0.1.16", "0.01.16"),
        raw.replace("\"build\":33", "\"build\":33,\"build\":34"),
        raw.replace("\"schema\":1", "\"schema\":2"), raw.replace("\"schema\":1", "\"url\":\"file\""),
        raw.replace("\"minimum\":33", "\"minimum\":34"), raw.replace("false", "\"false\""),
        raw.replace("x86_64", "arm64-v8a"), raw.replace("x86_64", "x86"), raw.replace(hash, hash.uppercase()),
        raw.replace("2033", "0"), raw.replace("2033", "2033.0"), raw.replace("2033", "\"2033\""),
        raw.replace("\"bytes\":3", "\"bytes\":134217729"), raw.replace("4033", "2147483648")
    )) reject("invalid") { UpdateStatus.parse(malformed.toByteArray()) }

    val start = URI("$RELEASES/latest/download/status.json")
    check(UpdateDownload.redirect(start, "/release") == URI("https://github.com/release"))
    for (href in listOf("", "http://github.com/", "//elsewhere.invalid/file",
        "https://github.com@elsewhere.invalid/", "https://guest@github.com/", "https://github.com:8443/",
        "https://example.github.com/", "https://github.com/#fragment", "file:///data/local/tmp")) {
        reject("untrusted") { UpdateDownload.redirect(start, href) }
    }

    // Intercept the updater's HTTPS transport in this test process only.
    val responses = ArrayDeque<Response>()
    URL.setURLStreamHandlerFactory { protocol ->
        if (protocol != "https") return@setURLStreamHandlerFactory null
        object : URLStreamHandler() {
            override fun openConnection(url: URL) = Fixture(url, responses.removeFirst())
        }
    }
    responses.add(Response(location = "https://release-assets.githubusercontent.com/asset?data=test"))
    responses.add(Response(raw.toByteArray()))
    check(UpdateDownload.status() == status)
    responses.add(Response(location = "https://elsewhere.invalid/release"))
    reject("untrusted") { UpdateDownload.status() }
    repeat(5) { responses.add(Response(location = "/again")) }
    reject("untrusted") { UpdateDownload.status() }
    responses.add(Response(ByteArray(MAX_STATUS_BYTES + 1)))
    reject("invalid") { UpdateDownload.status() }
    val target = File.createTempFile("update-test-", ".apk", File(args[2]))
    try {
        responses.add(Response(bytes))
        UpdateDownload.apk(status, "x86_64", target)
        check(target.readBytes().contentEquals(bytes))
        responses.add(Response("bad".toByteArray()))
        reject("untrusted") { UpdateDownload.apk(status, "x86_64", target) }
        responses.add(Response("ap".toByteArray()))
        reject("untrusted") { UpdateDownload.apk(status, "x86_64", target) }
        responses.add(Response("apks".toByteArray()))
        reject("invalid") { UpdateDownload.apk(status, "x86_64", target) }
        check(responses.isEmpty())
    } finally {
        check(target.delete())
    }
    println("Passed both APK ABI checks, status parsing, offer compatibility, redirects and bounded downloads.")
}

private fun reject(code: String, action: () -> Unit) {
    try {
        action()
        error("Accepted input that should have failed with $code")
    } catch (e: UpdateFailure) {
        check(code == e.code) { "Expected $code but got " + e.code }
    }
}

private data class Response(val body: ByteArray = ByteArray(0), val location: String? = null)

private class Fixture(url: URL, private val response: Response) : HttpsURLConnection(url) {
    override fun connect() { connected = true }
    override fun disconnect() { connected = false }
    override fun usingProxy() = false
    override fun getResponseCode(): Int {
        check(!instanceFollowRedirects && !useCaches && connectTimeout > 0 && readTimeout > 0)
        return if (response.location == null) 200 else 302
    }
    override fun getHeaderField(name: String?) = if (name == "Location") response.location else null
    override fun getContentLengthLong() = -1L
    override fun getInputStream() = ByteArrayInputStream(response.body)
    override fun getCipherSuite(): String = error("Unused in fixture")
    override fun getLocalCertificates(): Array<Certificate>? = null
    override fun getServerCertificates(): Array<Certificate> = error("Unused in fixture")
}
