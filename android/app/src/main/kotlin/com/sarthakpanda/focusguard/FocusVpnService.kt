package com.sarthakpanda.focusguard

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import androidx.core.app.NotificationCompat
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.nio.ByteBuffer
import kotlin.concurrent.thread

class FocusVpnService : VpnService() {
    companion object {
        const val ACTION_START = "com.sarthakpanda.focusguard.VPN_START"
        const val ACTION_STOP = "com.sarthakpanda.focusguard.VPN_STOP"
        private const val CHANNEL_ID = "focusguard_vpn"
        private const val NOTIF_ID = 2002

        @Volatile
        var isRunning: Boolean = false
    }

    private var vpnInterface: ParcelFileDescriptor? = null
    @Volatile
    private var workerRunning = false
    private var workerThread: Thread? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopVpn()
            return START_NOT_STICKY
        }
        startVpn()
        return START_STICKY
    }

    private fun startVpn() {
        ensureNotificationChannel()
        val notif = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, notif)
        }

        if (vpnInterface != null) {
            isRunning = true
            return
        }

        try {
            val builder = Builder()
                .setSession("Focus-Guard DNS Filter")
                .addAddress("10.89.0.1", 32)
                .addDnsServer("10.89.0.2")
                .addRoute("10.89.0.2", 32)
                .setMtu(1500)
                .setBlocking(true)

            try {
                builder.addAddress("fd00:89::1", 128)
                    .addDnsServer("fd00:89::2")
                    .addRoute("fd00:89::2", 128)
            } catch (_: Exception) {}

            try {
                builder.addDisallowedApplication(packageName)
            } catch (_: Exception) {}

            vpnInterface = builder.establish()
            val fd = vpnInterface ?: run {
                stopVpn()
                return
            }

            workerRunning = true
            isRunning = true
            BlocklistStore.rebuildActiveDomains(applicationContext)

            workerThread = thread(start = true, isDaemon = true, name = "FocusDnsVpn") {
                val input = FileInputStream(fd.fileDescriptor)
                val output = FileOutputStream(fd.fileDescriptor)
                val packet = ByteArray(4096)
                val upstreamIp = InetAddress.getByName("1.1.1.1")
                val fallbackIp = InetAddress.getByName("8.8.8.8")

                while (workerRunning) {
                    val len = try {
                        input.read(packet)
                    } catch (_: Exception) {
                        break
                    }
                    if (len <= 0) continue

                    val ver = (packet[0].toInt() ushr 4) and 0xF
                    val isV4 = ver == 4
                    val isV6 = ver == 6
                    if (!isV4 && !isV6) continue

                    val headerLen = if (isV4) (packet[0].toInt() and 0xF) * 4 else 40
                    if ((isV4 && headerLen < 20) || len < headerLen + 8 + 12) continue
                    val proto = if (isV4) packet[9].toInt() and 0xFF else packet[6].toInt() and 0xFF
                    if (proto != 17) continue // UDP only

                    val dstPort = ((packet[headerLen + 2].toInt() and 0xFF) shl 8) or (packet[headerLen + 3].toInt() and 0xFF)
                    if (dstPort != 53) continue

                    val dnsStart = headerLen + 8
                    val dnsLen = len - dnsStart
                    val dnsPayload = packet.copyOfRange(dnsStart, dnsStart + dnsLen)
                    val qname = parseDnsQname(dnsPayload)

                    val replyDns: ByteArray? = if (qname != null && BlocklistStore.isDomainBlocked(applicationContext, qname)) {
                        buildNxDomainDns(dnsPayload)
                    } else {
                        forwardDns(dnsPayload, upstreamIp, fallbackIp)
                    }

                    if (replyDns != null) {
                        val respPacket = if (isV4) wrapUdpIpv4Reply(packet, headerLen, replyDns) else wrapUdpIpv6Reply(packet, replyDns)
                        try {
                            synchronized(output) {
                                output.write(respPacket)
                            }
                        } catch (_: Exception) {
                            break
                        }
                    }
                }
            }
        } catch (_: Exception) {
            stopVpn()
        }
    }

    private fun forwardDns(query: ByteArray, primary: InetAddress, fallback: InetAddress): ByteArray? {
        for (target in listOf(primary, fallback)) {
            var socket: DatagramSocket? = null
            try {
                socket = DatagramSocket()
                protect(socket)
                socket.soTimeout = 2500
                socket.send(DatagramPacket(query, query.size, target, 53))
                val buf = ByteArray(2048)
                val recv = DatagramPacket(buf, buf.size)
                socket.receive(recv)
                return buf.copyOfRange(0, recv.length)
            } catch (_: Exception) {
                // try fallback
            } finally {
                try { socket?.close() } catch (_: Exception) {}
            }
        }
        return null
    }

    private fun parseDnsQname(dns: ByteArray): String? {
        if (dns.size < 13) return null
        val sb = StringBuilder()
        var idx = 12
        var guard = 0
        while (idx < dns.size && guard++ < 64) {
            val labelLen = dns[idx].toInt() and 0xFF
            if (labelLen == 0) break
            if ((labelLen and 0xC0) != 0) break
            idx++
            if (idx + labelLen > dns.size) return null
            if (sb.isNotEmpty()) sb.append('.')
            sb.append(String(dns, idx, labelLen, Charsets.US_ASCII))
            idx += labelLen
        }
        return sb.toString().ifEmpty { null }
    }

    private fun buildNxDomainDns(query: ByteArray): ByteArray {
        val resp = query.copyOf()
        if (resp.size >= 12) {
            resp[2] = ((resp[2].toInt() and 0x01) or 0x81).toByte() // QR=1, RD copied
            resp[3] = 0x83.toByte() // RA=1, RCODE=3 (NXDOMAIN)
            resp[6] = 0; resp[7] = 0 // ANCOUNT=0
            resp[8] = 0; resp[9] = 0 // NSCOUNT=0
            resp[10] = 0; resp[11] = 0 // ARCOUNT=0
        }
        return resp
    }

    private fun wrapUdpIpv4Reply(req: ByteArray, reqIhl: Int, dnsPayload: ByteArray): ByteArray {
        val ipLen = 20 + 8 + dnsPayload.size
        val out = ByteArray(ipLen)
        // IPv4 header (20 bytes)
        out[0] = 0x45.toByte()
        out[1] = 0
        out[2] = ((ipLen ushr 8) and 0xFF).toByte()
        out[3] = (ipLen and 0xFF).toByte()
        out[4] = req[4]; out[5] = req[5]
        out[6] = 0x40.toByte(); out[7] = 0
        out[8] = 64 // TTL
        out[9] = 17 // UDP
        // Swap src and dst IP
        System.arraycopy(req, 16, out, 12, 4)
        System.arraycopy(req, 12, out, 16, 4)
        val ipSum = ipChecksum(out, 0, 20)
        out[10] = ((ipSum ushr 8) and 0xFF).toByte()
        out[11] = (ipSum and 0xFF).toByte()

        // UDP header (swap ports)
        val udpStart = 20
        out[udpStart] = req[reqIhl + 2]
        out[udpStart + 1] = req[reqIhl + 3]
        out[udpStart + 2] = req[reqIhl]
        out[udpStart + 3] = req[reqIhl + 1]
        val udpLen = 8 + dnsPayload.size
        out[udpStart + 4] = ((udpLen ushr 8) and 0xFF).toByte()
        out[udpStart + 5] = (udpLen and 0xFF).toByte()
        System.arraycopy(dnsPayload, 0, out, udpStart + 8, dnsPayload.size)

        val udpSum = udpChecksum(out, 12, 16, udpStart, udpLen)
        out[udpStart + 6] = ((udpSum ushr 8) and 0xFF).toByte()
        out[udpStart + 7] = (udpSum and 0xFF).toByte()
        return out
    }

    private fun wrapUdpIpv6Reply(req: ByteArray, dnsPayload: ByteArray): ByteArray {
        val udpLen = 8 + dnsPayload.size
        val out = ByteArray(40 + udpLen)
        out[0] = 0x60.toByte()
        out[4] = ((udpLen ushr 8) and 0xFF).toByte()
        out[5] = (udpLen and 0xFF).toByte()
        out[6] = 17 // Next Header: UDP
        out[7] = 64 // Hop limit
        System.arraycopy(req, 24, out, 8, 16)  // Src = req Dst
        System.arraycopy(req, 8, out, 24, 16)  // Dst = req Src

        val udpStart = 40
        out[udpStart] = req[42]
        out[udpStart + 1] = req[43]
        out[udpStart + 2] = req[40]
        out[udpStart + 3] = req[41]
        out[udpStart + 4] = ((udpLen ushr 8) and 0xFF).toByte()
        out[udpStart + 5] = (udpLen and 0xFF).toByte()
        System.arraycopy(dnsPayload, 0, out, udpStart + 8, dnsPayload.size)

        val bb = ByteBuffer.allocate(40 + udpLen)
        bb.put(out, 8, 16)
        bb.put(out, 24, 16)
        bb.putInt(udpLen)
        bb.put(0); bb.put(0); bb.put(0); bb.put(17)
        bb.put(out, udpStart, udpLen)
        val arr = bb.array()
        arr[40 + 6] = 0
        arr[40 + 7] = 0
        var sum = ipChecksum(arr, 0, arr.size)
        if (sum == 0) sum = 0xFFFF
        out[udpStart + 6] = ((sum ushr 8) and 0xFF).toByte()
        out[udpStart + 7] = (sum and 0xFF).toByte()
        return out
    }

    private fun ipChecksum(buf: ByteArray, offset: Int, len: Int): Int {
        var sum = 0L
        var i = offset
        while (i < offset + len) {
            val hi = buf[i].toInt() and 0xFF
            val lo = if (i + 1 < offset + len) buf[i + 1].toInt() and 0xFF else 0
            sum += ((hi shl 8) or lo).toLong()
            i += 2
        }
        while ((sum ushr 16) != 0L) {
            sum = (sum and 0xFFFFL) + (sum ushr 16)
        }
        return (sum.inv() and 0xFFFFL).toInt()
    }

    private fun udpChecksum(buf: ByteArray, srcOff: Int, dstOff: Int, udpOff: Int, udpLen: Int): Int {
        val bb = ByteBuffer.allocate(12 + udpLen)
        bb.put(buf, srcOff, 4)
        bb.put(buf, dstOff, 4)
        bb.put(0)
        bb.put(17)
        bb.putShort(udpLen.toShort())
        bb.put(buf, udpOff, udpLen)
        val arr = bb.array()
        arr[12 + 6] = 0
        arr[12 + 7] = 0
        val res = ipChecksum(arr, 0, arr.size)
        return if (res == 0) 0xFFFF else res
    }

    private fun stopVpn() {
        workerRunning = false
        isRunning = false
        try { vpnInterface?.close() } catch (_: Exception) {}
        vpnInterface = null
        workerThread = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            val ch = NotificationChannel(CHANNEL_ID, "Focus-Guard Site Filter", NotificationManager.IMPORTANCE_LOW)
            nm.createNotificationChannel(ch)
        }
    }

    private fun buildNotification(): Notification =
        NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Focus-Guard Site Blocker")
            .setContentText("Filtering distracting websites locally")
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        if (BlocklistStore.isFocusCurrentlyBlocking(applicationContext)) {
            try {
                val am = getSystemService(ALARM_SERVICE) as android.app.AlarmManager
                val i = Intent(applicationContext, FocusVpnService::class.java).apply { action = ACTION_START }
                val pi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    android.app.PendingIntent.getForegroundService(applicationContext, 303, i, android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
                } else {
                    android.app.PendingIntent.getService(applicationContext, 303, i, android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
                }
                val triggerAt = System.currentTimeMillis() + 650L
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    am.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, triggerAt, pi)
                } else {
                    am.set(android.app.AlarmManager.RTC_WAKEUP, triggerAt, pi)
                }
            } catch (_: Exception) {}
        }
    }

    override fun onDestroy() {
        workerRunning = false
        isRunning = false
        try { vpnInterface?.close() } catch (_: Exception) {}
        super.onDestroy()
    }
}
