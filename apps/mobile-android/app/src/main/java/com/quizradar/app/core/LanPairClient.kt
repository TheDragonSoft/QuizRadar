package com.quizradar.app.core

import org.json.JSONObject
import java.io.IOException
import java.net.ConnectException
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.Base64
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLException
import javax.net.ssl.X509TrustManager

/**
 * Pinned-TLS client for ephemeral LAN HTTPS pairing (`quizradar://lan?...` or NSD + 6-digit PIN).
 *
 * Security guarantees:
 * - Host/port validation (`parseLanPairUri`) rejects public internet hosts (SSRF protection) and privileged ports.
 * - TLS verification pins the exact leaf certificate SHA-256 (`MessageDigest.isEqual`), preventing MITM on
 *   campus Wi-Fi while keeping `android:usesCleartextTraffic="false"` strictly intact.
 * - Exchanges data-only `BackupPayload` JSON (zero tokens/credentials).
 */
object LanPairClient {
    private val PIN_REGEX = Regex("^\\d{6}$")
    private const val VALIDATION_DUMMY_TOKEN = "0000000000000000000000000000000000000000000"

    data class ParsedLanUri(
        val host: String,
        val port: Int,
        val token: String,
        val fingerprintB64Url: String,
        val version: Int,
    )

    data class LanExchangeResult(
        val desktopPayloadJson: String,
        val desktopAssessmentsReplaced: Int,
    )

    fun parseAndValidate(uri: String): ParsedLanUri {
        val rawJson = parseLanPairUri(uri)
        val obj = JSONObject(rawJson)
        return ParsedLanUri(
            host = obj.getString("host"),
            port = obj.getInt("port"),
            token = obj.getString("token"),
            fingerprintB64Url = obj.getString("fingerprint_b64url"),
            version = obj.optInt("version", 1),
        )
    }

    fun validatePinPeerParams(
        host: String,
        port: Int,
        fingerprintB64Url: String,
        pin: String,
    ): Pair<ParsedLanUri, String> {
        val normalizedPin = pin.trim()
        require(PIN_REGEX.matches(normalizedPin)) { "PIN must be 6 digits." }
        val cleanHost = host.trim()
        require(!cleanHost.contains('&') && !cleanHost.contains('?') && !cleanHost.contains('/')) {
            "Invalid LAN peer host."
        }
        val cleanFp = fingerprintB64Url.trim()
        require(!cleanFp.contains('&') && !cleanFp.contains('?') && !cleanFp.contains('/')) {
            "Invalid LAN peer fingerprint."
        }
        val syntheticUri =
            "quizradar://lan?h=$cleanHost&p=$port&t=$VALIDATION_DUMMY_TOKEN&fp=$cleanFp&v=1"
        val parsed = parseAndValidate(syntheticUri)
        require(parsed.host == cleanHost && parsed.port == port && parsed.fingerprintB64Url == cleanFp) {
            "LAN peer parameters did not match validated URI."
        }
        return parsed to normalizedPin
    }

    fun exchange(
        uri: String,
        localPayloadJson: String,
        connectTimeoutMs: Int = 8_000,
        readTimeoutMs: Int = 20_000,
    ): LanExchangeResult {
        val parsed = parseAndValidate(uri)
        return executePinnedExchange(
            host = parsed.host,
            port = parsed.port,
            authSecret = parsed.token,
            fingerprintB64Url = parsed.fingerprintB64Url,
            localPayloadJson = localPayloadJson,
            connectTimeoutMs = connectTimeoutMs,
            readTimeoutMs = readTimeoutMs,
        )
    }

    fun exchangeWithPin(
        host: String,
        port: Int,
        fingerprintB64Url: String,
        pin: String,
        localPayloadJson: String,
        connectTimeoutMs: Int = 8_000,
        readTimeoutMs: Int = 20_000,
    ): LanExchangeResult {
        val (parsed, validPin) =
            validatePinPeerParams(
                host = host,
                port = port,
                fingerprintB64Url = fingerprintB64Url,
                pin = pin,
            )
        return executePinnedExchange(
            host = parsed.host,
            port = parsed.port,
            authSecret = "pin:$validPin",
            fingerprintB64Url = parsed.fingerprintB64Url,
            localPayloadJson = localPayloadJson,
            connectTimeoutMs = connectTimeoutMs,
            readTimeoutMs = readTimeoutMs,
        )
    }

    private fun executePinnedExchange(
        host: String,
        port: Int,
        authSecret: String,
        fingerprintB64Url: String,
        localPayloadJson: String,
        connectTimeoutMs: Int,
        readTimeoutMs: Int,
    ): LanExchangeResult {
        val expectedFp = Base64.getUrlDecoder().decode(fingerprintB64Url)
        require(expectedFp.size == 32) { "Invalid TLS certificate fingerprint length." }

        val trustManager =
            object : X509TrustManager {
                override fun checkClientTrusted(
                    chain: Array<out X509Certificate>?,
                    authType: String?,
                ) {
                    throw CertificateException("Client auth not supported.")
                }

                override fun checkServerTrusted(
                    chain: Array<out X509Certificate>?,
                    authType: String?,
                ) {
                    val leaf =
                        chain?.firstOrNull()
                            ?: throw CertificateException("Peer presented no TLS certificate.")
                    val actual = MessageDigest.getInstance("SHA-256").digest(leaf.encoded)
                    if (!MessageDigest.isEqual(actual, expectedFp)) {
                        throw CertificateException("Peer TLS certificate fingerprint mismatch.")
                    }
                }

                override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
            }

        val sslContext = SSLContext.getInstance("TLS")
        sslContext.init(null, arrayOf(trustManager), SecureRandom())

        val endpoint = URL("https://$host:$port/pair")
        val conn = (endpoint.openConnection() as HttpsURLConnection)
        try {
            conn.sslSocketFactory = sslContext.socketFactory
            conn.hostnameVerifier = HostnameVerifier { hostname, _ -> hostname == host }
            conn.requestMethod = "POST"
            conn.connectTimeout = connectTimeoutMs
            conn.readTimeout = readTimeoutMs
            conn.doOutput = true
            conn.setRequestProperty("Authorization", "Bearer $authSecret")
            conn.setRequestProperty("Content-Type", "application/json; charset=utf-8")

            val bodyBytes = localPayloadJson.toByteArray(StandardCharsets.UTF_8)
            conn.setFixedLengthStreamingMode(bodyBytes.size)
            conn.outputStream.use { out ->
                out.write(bodyBytes)
                out.flush()
            }

            val code = conn.responseCode
            if (code == 401) {
                throw IOException(
                    "Wi-Fi sync token or PIN was rejected (or expired). Start a fresh Wi-Fi Sync session on the host.",
                )
            }
            if (code !in 200..299) {
                val errText =
                    conn.errorStream?.bufferedReader(StandardCharsets.UTF_8)?.use { it.readText() }
                        ?.take(200)
                        .orEmpty()
                throw IOException("Peer rejected Wi-Fi sync (HTTP $code): $errText")
            }

            val responseText =
                conn.inputStream.bufferedReader(StandardCharsets.UTF_8).use { it.readText() }
            val root = JSONObject(responseText)
            val payloadObj = root.getJSONObject("payload")
            val reportObj = root.optJSONObject("mergeReport")
            val desktopReplaced = reportObj?.optInt("assessments_replaced", 0) ?: 0
            return LanExchangeResult(
                desktopPayloadJson = payloadObj.toString(),
                desktopAssessmentsReplaced = desktopReplaced,
            )
        } catch (e: SSLException) {
            throw IOException(
                "Peer TLS certificate fingerprint did not match. Ensure you picked the active session.",
                e,
            )
        } catch (e: SocketTimeoutException) {
            throw IOException(
                "Could not reach peer on local Wi-Fi ($host:$port). " +
                    "Campus Wi-Fi may block device-to-device traffic — try a mobile hotspot, NFC, or Share Sync File instead.",
                e,
            )
        } catch (e: ConnectException) {
            throw IOException(
                "Could not connect to peer at $host:$port. " +
                    "Make sure Wi-Fi Sync is open on the host and both devices share the same Wi-Fi/hotspot.",
                e,
            )
        } catch (e: UnknownHostException) {
            throw IOException(
                "Unable to resolve LAN peer host $host.",
                e,
            )
        } finally {
            conn.disconnect()
        }
    }
}
