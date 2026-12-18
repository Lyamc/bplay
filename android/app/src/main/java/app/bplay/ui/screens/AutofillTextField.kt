package app.bplay.ui.screens

import android.content.Context
import android.text.InputType
import android.text.method.PasswordTransformationMethod
import android.view.View
import android.view.ViewStructure
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.FrameLayout
import java.util.Locale

/**
 * Builds the web-style URI a password manager matches against a share's server
 * address. The address field is a bare hostname or IP, so the autofill domain
 * is exposed as `http://<host>` (or `https://<host>` for TLS-capable schemes).
 * Returns null when no address has been entered yet.
 */
internal fun autofillWebDomain(host: String, scheme: String): String? {
    var raw = host.trim()
    if (raw.isEmpty()) return null
    var parsedScheme = scheme.trim().lowercase(Locale.US)
    val schemeSeparator = raw.indexOf("://")
    if (schemeSeparator > 0) {
        val explicit = raw.substring(0, schemeSeparator).lowercase(Locale.US)
        if (explicit in SUPPORTED_WEB_SCHEMES) parsedScheme = explicit
        raw = raw.substring(schemeSeparator + 3)
    }
    raw = raw.substringBefore('/').substringBefore('?').substringBefore('#')
    if ('@' in raw) raw = raw.substringAfterLast('@')
    raw = raw.trim().trimEnd('.')
    if (raw.startsWith('[') && raw.endsWith(']')) raw = raw.substring(1, raw.length - 1)
    if (raw.isEmpty() || raw.any(Char::isWhitespace)) return null

    // If a host:port was pasted into the address field, strip the port for
    // IPv4/hostnames. A bare IPv6 literal has multiple colons and no dots.
    var hostPart = raw.lowercase(Locale.US)
    if (hostPart.contains(':') && '.' in hostPart) hostPart = hostPart.substringBefore(':')
    val authority = if (hostPart.contains(':')) "[$hostPart]" else hostPart

    val webScheme = if (parsedScheme == "https" || parsedScheme == "ftps") "https" else "http"
    return "$webScheme://$authority"
}

private val SUPPORTED_WEB_SCHEMES = setOf(
    "smb", "smbs", "ftp", "ftps", "http", "https",
)

/**
 * Native EditText that reports a web domain to the Autofill framework.
 *
 * Compose's virtual autofill structure only includes Compose text fields and
 * omits real AndroidView children, so the share form is rendered with native
 * views. Exposing the domain on the field node (and its container) lets password
 * managers offer credentials for the server address instead of the app package.
 */
internal class DomainEditText(context: Context) : EditText(context) {
    var webDomain: String? = null

    init {
        setBackground(null)
        setTextColor(android.graphics.Color.rgb(0xE8, 0xEA, 0xED))
        setHintTextColor(android.graphics.Color.argb(140, 0xE8, 0xEA, 0xED))
        textSize = 15f
        setPadding(0, 4, 0, 4)
        isSingleLine = true
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_YES
    }

    fun configureCredential(password: Boolean) {
        if (password) {
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
            transformationMethod = PasswordTransformationMethod.getInstance()
            setAutofillHints(View.AUTOFILL_HINT_PASSWORD)
            imeOptions = EditorInfo.IME_ACTION_DONE
        } else {
            inputType = InputType.TYPE_CLASS_TEXT
            transformationMethod = null
            setAutofillHints(View.AUTOFILL_HINT_USERNAME)
            imeOptions = EditorInfo.IME_ACTION_NEXT
        }
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_YES
    }

    override fun dispatchProvideAutofillStructure(structure: ViewStructure, flags: Int) {
        super.dispatchProvideAutofillStructure(structure, flags)
        webDomain?.let { runCatching { structure.setWebDomain(it) } }
    }
}

/**
 * Autofill-aware wrapper for a credential field. The container node also
 * carries the web domain so services that inspect a form container see it.
 */
internal class AutofillContainer(context: Context) : FrameLayout(context) {
    var webDomain: String? = null

    init {
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_YES
    }

    override fun dispatchProvideAutofillStructure(structure: ViewStructure, flags: Int) {
        super.dispatchProvideAutofillStructure(structure, flags)
        webDomain?.let { runCatching { structure.setWebDomain(it) } }
    }
}
