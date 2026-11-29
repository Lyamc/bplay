package app.bplay.ui.screens

import android.content.Context
import android.text.InputType
import android.text.method.PasswordTransformationMethod
import android.view.View
import android.view.ViewStructure
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView

/**
 * An EditText that reports [webDomain] to the autofill framework. Compose's
 * own text fields only expose the app package id, so password managers such as
 * Bitwarden offer credentials for this app instead of for the host the user
 * typed. A native view can override the autofill structure and add a web
 * domain, which is what those managers match against.
 */
private class DomainEditText(context: Context) : EditText(context) {
    var webDomain: String? = null
    var isPasswordField: Boolean = false

    init {
        setBackground(null)
        setTextColor(android.graphics.Color.rgb(0xE8, 0xEA, 0xED))
        setHintTextColor(android.graphics.Color.argb(140, 0xE8, 0xEA, 0xED))
        textSize = 15f
        setPadding(0, 4, 0, 4)
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_YES
    }

    override fun dispatchProvideAutofillStructure(structure: ViewStructure, flags: Int) {
        super.dispatchProvideAutofillStructure(structure, flags)
        webDomain?.let { runCatching { structure.setWebDomain(it) } }
    }
}

/**
 * Compose wrapper around a native EditText that carries the current share host
 * as its autofill web domain. [onValueChange] receives the full edited text.
 */
@Composable
fun AutofillTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    webDomain: String?,
    password: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val outline = MaterialTheme.colorScheme.outline
    val labelColor = MaterialTheme.colorScheme.onSurfaceVariant
    Column(modifier = modifier.fillMaxWidth()) {
        Text(label, style = MaterialTheme.typography.labelSmall, color = labelColor)
        AndroidView(
            modifier = Modifier
                .fillMaxWidth()
                .border(1.dp, SolidColor(outline), RoundedCornerShape(4.dp))
                .padding(horizontal = 12.dp, vertical = 8.dp),
            factory = { ctx ->
                DomainEditText(ctx).apply {
                    if (password) {
                        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
                        transformationMethod = PasswordTransformationMethod.getInstance()
                        setAutofillHints(View.AUTOFILL_HINT_PASSWORD)
                        imeOptions = EditorInfo.IME_ACTION_DONE
                    } else {
                        inputType = InputType.TYPE_CLASS_TEXT
                        setAutofillHints(View.AUTOFILL_HINT_USERNAME)
                        imeOptions = EditorInfo.IME_ACTION_NEXT
                    }
                    addTextChangedListener(object : android.text.TextWatcher {
                        override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
                        override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                            onValueChange(s?.toString().orEmpty())
                        }
                        override fun afterTextChanged(s: android.text.Editable?) {}
                    })
                }
            },
            update = { field ->
                field.webDomain = webDomain
                field.isPasswordField = password
                if (field.text?.toString() != value) {
                    field.setText(value)
                    field.setSelection(field.text?.length ?: 0)
                }
            },
        )
    }
}
