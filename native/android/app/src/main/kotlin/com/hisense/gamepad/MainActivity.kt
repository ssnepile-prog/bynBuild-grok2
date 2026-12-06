package com.hisense.gamepad

import android.Manifest
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppQosSettings
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.hisense.gamepad/hid"
    private var hidDevice: BluetoothHidDevice? = null
    private var hostDevice: BluetoothDevice? = null
    private var isRegistered = false
    private val handler = Handler(Looper.getMainLooper())

    // Full gamepad HID Descriptor (Generic Desktop Gamepad)
    // Supports: 13 buttons, Hat switch, 4 axes (LX LY RX RY), 2 triggers (LT RT)
    private val HID_DESCRIPTOR = byteArrayOf(
        0x05.toByte(), 0x01.toByte(),                    // Usage Page (Generic Desktop)
        0x09.toByte(), 0x05.toByte(),                    // Usage (Game Pad)
        0xA1.toByte(), 0x01.toByte(),                    // Collection (Application)
        0x85.toByte(), 0x01.toByte(),                    //   Report ID (1)

        // Buttons (13 buttons) - 2 bytes
        0x05.toByte(), 0x09.toByte(),                    //   Usage Page (Button)
        0x19.toByte(), 0x01.toByte(),                    //   Usage Minimum (Button 1)
        0x29.toByte(), 0x0D.toByte(),                    //   Usage Maximum (Button 13)
        0x15.toByte(), 0x00.toByte(),                    //   Logical Minimum (0)
        0x25.toByte(), 0x01.toByte(),                    //   Logical Maximum (1)
        0x75.toByte(), 0x01.toByte(),                    //   Report Size (1)
        0x95.toByte(), 0x0D.toByte(),                    //   Report Count (13)
        0x81.toByte(), 0x02.toByte(),                    //   Input (Data,Var,Abs)
        0x75.toByte(), 0x03.toByte(),                    //   Report Size (3) padding
        0x95.toByte(), 0x01.toByte(),                    //   Report Count (1)
        0x81.toByte(), 0x03.toByte(),                    //   Input (Const)

        // Hat switch
        0x05.toByte(), 0x01.toByte(),                    //   Usage Page (Generic Desktop)
        0x09.toByte(), 0x39.toByte(),                    //   Usage (Hat switch)
        0x15.toByte(), 0x00.toByte(),                    //   Logical Minimum (0)
        0x25.toByte(), 0x07.toByte(),                    //   Logical Maximum (7)
        0x35.toByte(), 0x00.toByte(),                    //   Physical Minimum (0)
        0x46.toByte(), 0x3B.toByte(), 0x01.toByte(),     //   Physical Maximum (315)
        0x65.toByte(), 0x14.toByte(),                    //   Unit (Eng Rot:Angular Pos)
        0x75.toByte(), 0x04.toByte(),                    //   Report Size (4)
        0x95.toByte(), 0x01.toByte(),                    //   Report Count (1)
        0x81.toByte(), 0x02.toByte(),                    //   Input (Data,Var,Abs)
        0x75.toByte(), 0x04.toByte(),                    //   Report Size (4) padding
        0x95.toByte(), 0x01.toByte(),                    //   Report Count (1)
        0x81.toByte(), 0x03.toByte(),                    //   Input (Const)

        // Axes X Y Z Rz (LX LY RX RY) - signed 8-bit
        0x05.toByte(), 0x01.toByte(),                    //   Usage Page (Generic Desktop)
        0x09.toByte(), 0x30.toByte(),                    //   Usage (X)
        0x09.toByte(), 0x31.toByte(),                    //   Usage (Y)
        0x09.toByte(), 0x32.toByte(),                    //   Usage (Z)
        0x09.toByte(), 0x35.toByte(),                    //   Usage (Rz)
        0x15.toByte(), 0x81.toByte(),                    //   Logical Minimum (-127)
        0x25.toByte(), 0x7F.toByte(),                    //   Logical Maximum (127)
        0x75.toByte(), 0x08.toByte(),                    //   Report Size (8)
        0x95.toByte(), 0x04.toByte(),                    //   Report Count (4)
        0x81.toByte(), 0x02.toByte(),                    //   Input (Data,Var,Abs)

        // Triggers LT RT - 0..255
        0x05.toByte(), 0x02.toByte(),                    //   Usage Page (Simulation Controls)
        0x09.toByte(), 0xC4.toByte(),                    //   Usage (Accelerator)
        0x09.toByte(), 0xC5.toByte(),                    //   Usage (Brake)
        0x15.toByte(), 0x00.toByte(),                    //   Logical Minimum (0)
        0x26.toByte(), 0xFF.toByte(), 0x00.toByte(),     //   Logical Maximum (255)
        0x75.toByte(), 0x08.toByte(),                    //   Report Size (8)
        0x95.toByte(), 0x02.toByte(),                    //   Report Count (2)
        0x81.toByte(), 0x02.toByte(),                    //   Input (Data,Var,Abs)

        0xC0.toByte()                                    // End Collection
    )

    private val sdpSettings = BluetoothHidDeviceAppSdpSettings(
        "Hisense Gamepad",
        "Virtual Bluetooth Gamepad for Android TV / GeForce Now",
        "HisensePad",
        BluetoothHidDevice.SUBCLASS1_GAMEPAD,
        HID_DESCRIPTOR
    )

    private val qosOut = BluetoothHidDeviceAppQosSettings(
        BluetoothHidDeviceAppQosSettings.SERVICE_BEST_EFFORT,
        800, 9, 0, 11250, BluetoothHidDeviceAppQosSettings.MAX
    )

    private val callback = object : BluetoothHidDevice.Callback() {
        override fun onAppStatusChanged(pluggedDevice: BluetoothDevice?, registered: Boolean) {
            isRegistered = registered
        }

        override fun onConnectionStateChanged(device: BluetoothDevice?, state: Int) {
            if (state == BluetoothProfile.STATE_CONNECTED) {
                hostDevice = device
            } else if (state == BluetoothProfile.STATE_DISCONNECTED) {
                if (hostDevice == device) hostDevice = null
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startHid" -> {
                    startHid { success -> result.success(success) }
                }
                "disconnect" -> {
                    disconnect()
                    result.success(true)
                }
                "getConnectedDevice" -> {
                    val dev = hostDevice
                    if (dev != null) {
                        val name = try {
                            if (ActivityCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED) {
                                dev.name ?: "Unknown"
                            } else "Unknown"
                        } catch (e: Exception) { "Unknown" }
                        result.success(mapOf("name" to name, "address" to dev.address))
                    } else {
                        result.success(null)
                    }
                }
                "sendReport" -> {
                    val data = call.argument<List<Int>>("data")
                    if (data != null) {
                        sendReport(data.map { it.toByte() }.toByteArray())
                        result.success(true)
                    } else {
                        result.error("NO_DATA", "No report data", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startHid(callbackResult: (Boolean) -> Unit) {
        val btManager = getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
        val adapter = btManager.adapter
        if (adapter == null || !adapter.isEnabled) {
            callbackResult(false)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (ActivityCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) {
                callbackResult(false)
                return
            }
        }

        adapter.getProfileProxy(this, object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                if (profile == BluetoothProfile.HID_DEVICE) {
                    hidDevice = proxy as BluetoothHidDevice
                    val registered = hidDevice?.registerApp(sdpSettings, null, qosOut, { r -> r.run() }, callback) ?: false
                    handler.post {
                        isRegistered = registered
                        callbackResult(registered)
                    }
                }
            }

            override fun onServiceDisconnected(profile: Int) {
                hidDevice = null
                isRegistered = false
            }
        }, BluetoothProfile.HID_DEVICE)
    }

    private fun disconnect() {
        hostDevice?.let { dev ->
            if (ActivityCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED) {
                hidDevice?.disconnect(dev)
            }
        }
        hidDevice?.unregisterApp()
        hostDevice = null
        isRegistered = false
    }

    private fun sendReport(data: ByteArray) {
        val dev = hostDevice ?: return
        if (ActivityCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) return
        // data matches descriptor; id passed separately
        // val report = ByteArray(data.size + 1)
        // report[0] = 0x01
        // System.arraycopy...
        hidDevice?.sendReport(dev, 1, data)
    }

    override fun onDestroy() {
        disconnect()
        super.onDestroy()
    }
}
