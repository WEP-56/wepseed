package com.wepseed.wepseed

import android.content.Context
import android.net.Uri
import android.os.Build
import android.webkit.*
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import androidx.webkit.ProfileStore
import io.flutter.plugin.common.*
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayInputStream

fun browserAvailable() = Build.VERSION.SDK_INT >= 24 &&
    WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE) &&
    WebViewFeature.isFeatureSupported(WebViewFeature.SERVICE_WORKER_BASIC_USAGE) &&
    WebViewFeature.isFeatureSupported(WebViewFeature.SERVICE_WORKER_SHOULD_INTERCEPT_REQUEST)

// WebKit refuses to delete profiles loaded in this process. Switch names
// atomically, then reclaim retired profiles before opening them on next launch.
class PluginProfiles(context: Context) {
    private val prefs = context.getSharedPreferences("plugin-profiles", Context.MODE_PRIVATE)
    private val retired get() = prefs.getStringSet("retired", emptySet()).orEmpty()

    fun current(key: String) = prefs.getString(key, key)!!

    fun clear(key: String) {
        require(key.matches(Regex("plugin_[a-f0-9]{64}")))
        val old = current(key)
        check(prefs.edit()
            .putString(key, "plugin_" + java.util.UUID.randomUUID())
            .putStringSet("retired", retired + old)
            .commit())
        reclaim()
    }

    fun reclaim() {
        if (retired.isEmpty() || !browserAvailable()) return
        val store = ProfileStore.getInstance()
        val pending = retired.filterTo(mutableSetOf()) { name ->
            try {
                store.deleteProfile(name)
                false
            } catch (_: IllegalStateException) {
                true
            }
        }
        prefs.edit().putStringSet("retired", pending).apply()
    }
}

class PluginBrowserFactory(private val messenger: BinaryMessenger, private val profiles: PluginProfiles) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        BrowserView(context, MethodChannel(messenger,"wepseed/plugin-view/$viewId"),args as Map<*,*>, profiles)
}

private class BrowserView(context: Context, val channel: MethodChannel, args: Map<*,*>, profiles: PluginProfiles) : PlatformView {
    private val web = WebView(context)
    private var status = 0
    private var retry: String? = null

    init {
        val name = profiles.current(args["profile"] as String)
        val origins = (args["origins"] as List<*>).toSet()
        fun allowed(uri: Uri): Boolean {
            if (uri.scheme != "https" || uri.userInfo != null) return false
            val host = uri.host?.lowercase() ?: return false
            val port = if (uri.port == -1 || uri.port == 443) "" else ":${uri.port}"
            return "https://$host$port" in origins
        }
        fun intercept(uri: Uri): WebResourceResponse? =
            if (allowed(uri)) null else WebResourceResponse("text/plain","utf-8",403,"Forbidden",emptyMap(),ByteArrayInputStream(ByteArray(0)))
        WebViewCompat.setProfile(web,name)
        val profile = WebViewCompat.getProfile(web)
        check(profile.name == name)
        profile.cookieManager.setAcceptThirdPartyCookies(web,false)
        profile.serviceWorkerController.setServiceWorkerClient(object : ServiceWorkerClient() {
            override fun shouldInterceptRequest(request: WebResourceRequest) = intercept(request.url)
        })
        web.settings.apply {
            javaScriptEnabled=true
            domStorageEnabled=true
            allowFileAccess=false
            allowContentAccess=false
            mixedContentMode=WebSettings.MIXED_CONTENT_NEVER_ALLOW
            setSupportMultipleWindows(true)
            setGeolocationEnabled(false)
        }
        web.setDownloadListener { _,_,_,_,_ -> }
        web.webViewClient=object:WebViewClient(){
            override fun onPageStarted(view:WebView, url:String, icon:android.graphics.Bitmap?){
                channel.invokeMethod("navigation",url)
            }
            override fun shouldOverrideUrlLoading(view:WebView, request:WebResourceRequest)=!allowed(request.url)
            override fun shouldInterceptRequest(view:WebView, request:WebResourceRequest)=intercept(request.url)
            override fun onReceivedHttpError(view:WebView, request:WebResourceRequest, error:WebResourceResponse){
                if(request.isForMainFrame){
                    status=error.statusCode
                    retry=error.responseHeaders?.entries?.find{it.key.equals("retry-after",true)}?.value
                }
            }
        }
        channel.setMethodCallHandler {call,result->
            when(call.method){
                "probe" -> web.evaluateJavascript(call.arguments as String){data->
                    result.success(mapOf("data" to data,"status" to status,"retry" to retry))
                    status=0
                }
                "back" -> {if(web.canGoBack()) web.goBack();result.success(null)}
                "reload" -> {web.reload();result.success(null)}
                else -> result.notImplemented()
            }
        }
        val url=args["url"] as String
        require(allowed(Uri.parse(url)))
        web.loadUrl(url)
    }
    override fun getView()=web
    override fun dispose(){
        channel.setMethodCallHandler(null)
        web.stopLoading()
        web.destroy()
    }
}
