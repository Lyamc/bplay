package app.bplay.ui.screens

import android.app.AlertDialog
import android.app.Dialog
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewTreeObserver
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import app.bplay.data.ShareDraft
import app.bplay.data.TestResult
import app.bplay.data.looksLikeIpv4
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.net.Inet4Address
import java.net.InetAddress
import java.util.Locale
import kotlin.math.roundToInt

private val protocols = listOf(
    "smb" to "SMB",
    "ftp" to "FTP",
    "http" to "WebDAV (HTTP)",
)

/**
 * Native Android share dialog. The form is built from platform views rather
 * than Compose because Compose's virtual autofill structure replaces real child
 * views, which would hide the username/password fields from password managers.
 * The credential fields expose the server address as their autofill web domain.
 */
@Composable
fun ShareDialog(
    initial: ShareDraft = ShareDraft(),
    isEdit: Boolean = false,
    title: String? = null,
    onTest: (ShareDraft, (TestResult) -> Unit) -> Unit,
    onSave: (ShareDraft) -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val colors = MaterialTheme.colorScheme
    val latestOnTest = rememberUpdatedState(onTest)
    val latestOnSave = rememberUpdatedState(onSave)
    val latestOnDismiss = rememberUpdatedState(onDismiss)

    DisposableEffect(initial, isEdit, title) {
        val dialog = NativeShareDialog(
            context = context,
            density = density.density,
            surface = colors.surface.toArgb(),
            onSurface = colors.onSurface.toArgb(),
            onSurfaceVariant = colors.onSurfaceVariant.toArgb(),
            outline = colors.outline.toArgb(),
            primary = colors.primary.toArgb(),
            error = colors.error.toArgb(),
            initial = initial,
            isEdit = isEdit,
            title = title,
            onTest = { draft, cb -> latestOnTest.value(draft, cb) },
            onSave = { latestOnSave.value(it) },
            onDismissRequest = { latestOnDismiss.value() },
        )
        dialog.show()
        onDispose { dialog.dismissNow() }
    }
}

private class NativeShareDialog(
    private val context: Context,
    private val density: Float,
    private val surface: Int,
    private val onSurface: Int,
    private val onSurfaceVariant: Int,
    private val outline: Int,
    private val primary: Int,
    private val error: Int,
    initial: ShareDraft,
    private val isEdit: Boolean,
    title: String?,
    private val onTest: (ShareDraft, (TestResult) -> Unit) -> Unit,
    private val onSave: (ShareDraft) -> Unit,
    private val onDismissRequest: () -> Unit,
) {
    private val dialog = Dialog(context)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var draft = initial
    private var testing = false
    private var resolveJob: Job? = null
    private var layoutListener: ViewTreeObserver.OnGlobalLayoutListener? = null
    private val credentialFields = mutableListOf<Pair<AutofillContainer, DomainEditText>>()

    private lateinit var scroll: MaxHeightScrollView
    private lateinit var nameField: EditText
    private lateinit var protocolButton: TextView
    private lateinit var hostField: EditText
    private lateinit var hostHint: TextView
    private lateinit var portField: EditText
    private lateinit var shareLabel: TextView
    private lateinit var shareField: EditText
    private lateinit var shareSupport: TextView
    private lateinit var pathField: EditText
    private lateinit var userField: DomainEditText
    private lateinit var passField: DomainEditText
    private lateinit var domainGroup: LinearLayout
    private lateinit var domainField: EditText
    private lateinit var testButton: TextView
    private lateinit var resultText: TextView
    private lateinit var saveButton: TextView

    init {
        dialog.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE)
        val content = buildContent(title)
        dialog.setContentView(content)
        dialog.setCanceledOnTouchOutside(true)
        dialog.setOnCancelListener { onDismissRequest() }
        dialog.window?.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            setLayout(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.WRAP_CONTENT,
            )
            setGravity(Gravity.CENTER)
            setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        }
        updateSchemeUi()
        updateAutofillDomain()
        updateTestState()
        scheduleHostResolve(hostField.text?.toString().orEmpty())
        val decor = dialog.window?.decorView
        if (decor != null) {
            val listener = ViewTreeObserver.OnGlobalLayoutListener { updateScrollHeight() }
            layoutListener = listener
            decor.viewTreeObserver.addOnGlobalLayoutListener(listener)
        }
    }

    private fun updateScrollHeight() {
        val decor = dialog.window?.decorView ?: return
        val insets = decor.rootWindowInsets
        val imeBottom = when {
            insets == null -> 0
            android.os.Build.VERSION.SDK_INT >= 30 ->
                insets.getInsets(android.view.WindowInsets.Type.ime()).bottom
            else -> @Suppress("DEPRECATION") insets.systemWindowInsetBottom
        }
        val availablePx = context.resources.displayMetrics.heightPixels - imeBottom
        val maxDp = ((availablePx / density).roundToInt() - 170).coerceIn(160, 460)
        val maxPx = maxDp.dp()
        if (scroll.maxHeight != maxPx) {
            scroll.maxHeight = maxPx
            scroll.requestLayout()
        }
    }

    fun show() {
        runCatching { if (!dialog.isShowing) dialog.show() }
    }

    fun dismissNow() {
        layoutListener?.let { listener ->
            runCatching {
                dialog.window?.decorView?.viewTreeObserver?.removeOnGlobalLayoutListener(listener)
            }
        }
        layoutListener = null
        resolveJob?.cancel()
        scope.cancel()
        runCatching { if (dialog.isShowing) dialog.dismiss() }
    }

    private fun Int.dp(): Int = (this * density).roundToInt()

    private fun buildContent(title: String?): View {
        val outer = FrameLayout(context).apply {
            setPadding(20.dp(), 14.dp(), 20.dp(), 14.dp())
        }
        val card = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                cornerRadius = 24f * density
                setColor(surface)
            }
            setPadding(24.dp(), 18.dp(), 24.dp(), 12.dp())
        }
        outer.addView(
            card,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )

        val heading = TextView(context).apply {
            text = title ?: if (isEdit) "Edit share" else "Add network share"
            textSize = 20f
            setTextColor(onSurface)
            setTypeface(typeface, Typeface.BOLD)
        }
        card.addView(
            heading,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { bottomMargin = 6.dp() },
        )

        scroll = MaxHeightScrollView(context).apply {
            isFillViewport = false
            maxHeight = 460.dp()
        }
        val form = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
        }
        scroll.addView(
            form,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        card.addView(
            scroll,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )

        // Name
        val nameRow = addTextField(
            form = form,
            label = "Name",
            value = draft.name,
            inputType = InputType.TYPE_CLASS_TEXT,
        )
        nameField = nameRow.edit
        nameField.onChanged { updateTestState() }

        // Protocol picker
        protocolButton = outlinedButton("Protocol: SMB  ▾").apply {
            gravity = Gravity.CENTER_VERTICAL
            setOnClickListener {
                val labels = protocols.map { it.second }.toTypedArray()
                AlertDialog.Builder(context)
                    .setTitle("Protocol")
                    .setItems(labels) { _, index ->
                        draft = draft.copy(scheme = protocols[index].first)
                        updateSchemeUi()
                        updateAutofillDomain()
                        updateTestState()
                    }
                    .show()
            }
        }
        form.addView(
            protocolButton,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = 10.dp() },
        )

        // Host / IP
        val hostRow = addTextField(
            form = form,
            label = "Host / IP",
            value = draft.host,
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI,
            hint = "",
        )
        hostField = hostRow.edit
        hostHint = hostRow.supporting
        hostHint.visibility = View.GONE
        hostField.onChanged { text ->
            val trimmed = text.trim()
            val separator = trimmed.indexOf("://")
            if (separator > 0) {
                val explicit = trimmed.substring(0, separator).lowercase(Locale.US)
                if (protocols.any { it.first == explicit } && explicit != draft.scheme) {
                    draft = draft.copy(scheme = explicit)
                    updateSchemeUi()
                }
            }
            updateAutofillDomain()
            scheduleHostResolve(text)
            updateTestState()
        }

        // Port
        val portRow = addTextField(
            form = form,
            label = "Port (optional)",
            value = draft.port,
            inputType = InputType.TYPE_CLASS_NUMBER,
            supporting = "Leave blank for the default port",
        )
        portField = portRow.edit
        portField.onChanged { text ->
            val digits = text.filter(Char::isDigit)
            if (digits != text) {
                portField.setText(digits)
                portField.setSelection(digits.length)
                return@onChanged
            }
            updateTestState()
        }

        // Share name / root folder
        val shareRow = addTextField(
            form = form,
            label = if (draft.scheme == "smb") "Share name" else "Share (optional)",
            value = draft.share,
            inputType = InputType.TYPE_CLASS_TEXT,
            supporting = shareSupportText(draft.scheme),
        )
        shareLabel = shareRow.label
        shareField = shareRow.edit
        shareSupport = shareRow.supporting

        // Sub-path
        val pathRow = addTextField(
            form = form,
            label = "Sub-path (optional)",
            value = draft.path,
            inputType = InputType.TYPE_CLASS_TEXT,
            supporting = "A folder inside that share, e.g. Movies/2024",
        )
        pathField = pathRow.edit

        // Username and password: native views carrying the host web domain.
        userField = addCredentialField(
            form = form,
            label = "Username",
            value = draft.user,
            password = false,
        )
        passField = addCredentialField(
            form = form,
            label = if (isEdit) "Password (leave blank to keep)" else "Password",
            value = draft.pass,
            password = true,
        )

        // Domain (SMB only)
        domainGroup = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
        }
        val domainRow = addTextField(
            form = domainGroup,
            label = "Domain (optional)",
            value = draft.domain,
            inputType = InputType.TYPE_CLASS_TEXT,
            topMargin = 0,
        )
        domainField = domainRow.edit
        form.addView(
            domainGroup,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = 10.dp() },
        )

        // Test + result
        val resultRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        testButton = outlinedButton("Test").apply {
            setOnClickListener { runTest() }
        }
        resultText = TextView(context).apply {
            textSize = 13f
            setTextColor(onSurfaceVariant)
            visibility = View.GONE
        }
        resultRow.addView(
            testButton,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        resultRow.addView(
            resultText,
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = 8.dp()
            },
        )
        form.addView(
            resultRow,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = 14.dp() },
        )

        // Actions
        val actions = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
        }
        val cancelButton = textButton("Cancel").apply {
            setOnClickListener { onDismissRequest() }
        }
        saveButton = textButton("Save").apply {
            setOnClickListener {
                if (!testing) onSave(collectDraft())
            }
        }
        actions.addView(cancelButton)
        actions.addView(saveButton)
        form.addView(
            actions,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = 4.dp() },
        )
        return outer
    }

    private data class FieldRow(
        val edit: EditText,
        val label: TextView,
        val supporting: TextView,
    )

    private fun addTextField(
        form: LinearLayout,
        label: String,
        value: String,
        inputType: Int,
        supporting: String? = null,
        hint: String? = null,
        topMargin: Int = 10,
    ): FieldRow {
        val group = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
        }
        val labelView = TextView(context).apply {
            text = label
            textSize = 12f
            setTextColor(onSurfaceVariant)
        }
        val edit = EditText(context).apply {
            setText(value)
            setSelection(text.length)
            textSize = 15f
            setTextColor(onSurface)
            setHintTextColor(withAlpha(onSurfaceVariant, 0.75f))
            if (!hint.isNullOrEmpty()) this.hint = hint
            this.inputType = inputType
            setSingleLine(true)
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
            setPadding(14.dp(), 11.dp(), 14.dp(), 11.dp())
            background = fieldBackground()
        }
        val supportView = TextView(context).apply {
            textSize = 12f
            setTextColor(onSurfaceVariant)
            if (supporting.isNullOrEmpty()) {
                text = ""
                visibility = View.GONE
            } else {
                text = supporting
                visibility = View.VISIBLE
            }
            setPadding(12.dp(), 4.dp(), 0, 0)
        }
        group.addView(labelView)
        group.addView(
            edit,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { this.topMargin = 4.dp() },
        )
        group.addView(
            supportView,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        form.addView(
            group,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { this.topMargin = topMargin.dp() },
        )
        return FieldRow(edit, labelView, supportView)
    }

    private fun addCredentialField(
        form: LinearLayout,
        label: String,
        value: String,
        password: Boolean,
    ): DomainEditText {
        val group = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
        }
        val labelView = TextView(context).apply {
            text = label
            textSize = 12f
            setTextColor(onSurfaceVariant)
        }
        val container = AutofillContainer(context)
        val edit = DomainEditText(context).apply {
            configureCredential(password)
            setText(value)
            setSelection(text.length)
            textSize = 15f
            setTextColor(onSurface)
            setHintTextColor(withAlpha(onSurfaceVariant, 0.75f))
            contentDescription = label
            setPadding(14.dp(), 11.dp(), 14.dp(), 11.dp())
            background = fieldBackground()
            isSingleLine = true
        }
        container.addView(
            edit,
            FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ),
        )
        group.addView(labelView)
        group.addView(
            container,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = 4.dp() },
        )
        form.addView(
            group,
            LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = 10.dp() },
        )
        credentialFields += container to edit
        edit.onChanged { updateTestState() }
        return edit
    }

    private fun fieldBackground(): GradientDrawable = GradientDrawable().apply {
        cornerRadius = 6f * density
        setColor(Color.TRANSPARENT)
        setStroke(1.dp(), outline)
    }

    private fun outlinedButton(label: String): TextView = TextView(context).apply {
        text = label
        gravity = Gravity.CENTER
        textSize = 14f
        setTextColor(primary)
        isClickable = true
        isFocusable = true
        setPadding(18.dp(), 10.dp(), 18.dp(), 10.dp())
        background = GradientDrawable().apply {
            cornerRadius = 20f * density
            setColor(Color.TRANSPARENT)
            setStroke(1.dp(), outline)
        }
    }

    private fun textButton(label: String): TextView = TextView(context).apply {
        text = label
        gravity = Gravity.CENTER
        textSize = 14f
        setTextColor(primary)
        isClickable = true
        isFocusable = true
        setPadding(14.dp(), 10.dp(), 14.dp(), 10.dp())
    }

    private fun withAlpha(color: Int, alpha: Float): Int =
        Color.argb(
            (alpha.coerceIn(0f, 1f) * 255f).roundToInt(),
            Color.red(color),
            Color.green(color),
            Color.blue(color),
        )

    private fun EditText.onChanged(after: (String) -> Unit) {
        addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                after(s?.toString().orEmpty())
            }
            override fun afterTextChanged(s: Editable?) {}
        })
    }

    private fun shareSupportText(scheme: String): String =
        if (scheme == "smb") {
            "The top-level share to open, e.g. media. Leave blank to test the host only."
        } else {
            "Folder at the server root (optional)."
        }

    private fun protocolLabel(scheme: String): String =
        protocols.firstOrNull { it.first == scheme }?.second ?: scheme

    private fun updateSchemeUi() {
        val smb = draft.scheme == "smb"
        protocolButton.text = "Protocol: ${protocolLabel(draft.scheme)}  ▾"
        shareLabel.text = if (smb) "Share name" else "Share (optional)"
        shareSupport.text = shareSupportText(draft.scheme)
        domainGroup.visibility = if (smb) View.VISIBLE else View.GONE
    }

    private fun collectedHostParts(): Pair<String, String> {
        val raw = hostField.text?.toString().orEmpty().trim()
        val afterScheme = if ("://" in raw) raw.substringAfter("://") else raw
        val (host, portFromHost) = ShareDraft.splitHostPort(afterScheme.substringBefore('/'))
        val portTyped = portField.text?.toString().orEmpty().filter(Char::isDigit)
        return host to portTyped.ifBlank { portFromHost }
    }

    private fun collectDraft(): ShareDraft {
        val (host, port) = collectedHostParts()
        return draft.copy(
            name = nameField.text?.toString().orEmpty().trim(),
            host = host,
            port = port,
            share = shareField.text?.toString().orEmpty(),
            path = pathField.text?.toString().orEmpty(),
            user = userField.text?.toString().orEmpty(),
            pass = passField.text?.toString().orEmpty(),
            domain = domainField.text?.toString().orEmpty(),
        )
    }

    private fun updateAutofillDomain() {
        val (host, _) = collectedHostParts()
        val domain = autofillWebDomain(host, draft.scheme)
        credentialFields.forEach { (container, field) ->
            val changed = container.webDomain != domain || field.webDomain != domain
            container.webDomain = domain
            field.webDomain = domain
            if (changed && field.hasFocus() && domain != null) {
                field.post {
                    if (field.hasFocus()) {
                        runCatching {
                            context.getSystemService(android.view.autofill.AutofillManager::class.java)
                                ?.requestAutofill(field)
                        }
                    }
                }
            }
        }
    }

    private fun scheduleHostResolve(rawInput: String) {
        val raw = rawInput.trim()
        val afterScheme = if ("://" in raw) raw.substringAfter("://") else raw
        val host = afterScheme.substringBefore('/')
        resolveJob?.cancel()
        if (host.isEmpty() || looksLikeIpv4(host)) {
            hostHint.visibility = View.GONE
            return
        }
        resolveJob = scope.launch {
            delay(350)
            val addr = withContext(Dispatchers.IO) {
                runCatching {
                    val all = InetAddress.getAllByName(host)
                    (all.firstOrNull { it is Inet4Address } ?: all.firstOrNull())?.hostAddress
                }.getOrNull()
            }
            if (addr == null) {
                hostHint.text = "Could not resolve this name"
                hostHint.setTextColor(error)
                hostHint.visibility = View.VISIBLE
            } else if (addr != host) {
                hostHint.text = "Resolves to $addr"
                hostHint.setTextColor(onSurfaceVariant)
                hostHint.visibility = View.VISIBLE
            } else {
                hostHint.visibility = View.GONE
            }
        }
    }

    private fun updateTestState() {
        val canSave = nameField.text?.toString().orEmpty().isNotBlank() &&
            hostField.text?.toString().orEmpty().isNotBlank()
        val enabled = canSave && !testing
        testButton.text = if (testing) "Testing…" else "Test"
        testButton.isEnabled = enabled
        testButton.alpha = if (enabled) 1f else 0.4f
        saveButton.isEnabled = enabled
        saveButton.alpha = if (enabled) 1f else 0.4f
    }

    private fun runTest() {
        if (testing) return
        val current = collectDraft()
        draft = current
        testing = true
        resultText.visibility = View.GONE
        updateTestState()
        onTest(current) { result ->
            testing = false
            if (!dialog.isShowing) return@onTest
            resultText.text = if (result.ok) "✓ ${result.message}" else "✗ ${result.message}"
            resultText.setTextColor(if (result.ok) primary else error)
            resultText.visibility = View.VISIBLE
            updateTestState()
        }
    }
}

private class MaxHeightScrollView(context: Context) : ScrollView(context) {
    var maxHeight: Int = Int.MAX_VALUE

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val mode = MeasureSpec.getMode(heightMeasureSpec)
        val size = MeasureSpec.getSize(heightMeasureSpec)
        val limited = when {
            mode == MeasureSpec.UNSPECIFIED && maxHeight != Int.MAX_VALUE ->
                MeasureSpec.makeMeasureSpec(maxHeight, MeasureSpec.AT_MOST)
            mode != MeasureSpec.UNSPECIFIED && size > maxHeight ->
                MeasureSpec.makeMeasureSpec(maxHeight, MeasureSpec.AT_MOST)
            else -> heightMeasureSpec
        }
        super.onMeasure(widthMeasureSpec, limited)
    }
}
