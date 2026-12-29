import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// No formatter/listener rewrites text or clears the IME composing range.
// Limits apply after composition, allowing Vietnamese dead keys/Telex edits.
class ClinicTextField extends TextFormField {
  ClinicTextField({
    super.key,
    super.controller,
    super.focusNode,
    super.decoration,
    super.keyboardType,
    super.textCapitalization,
    super.textInputAction,
    super.maxLength,
    super.maxLines = 1,
    super.enabled,
    super.readOnly,
    super.obscureText,
    super.style,
    super.validator,
    super.onChanged,
    ValueChanged<String>? onSubmitted,
    super.autofillHints,
    // Let the Vietnamese IME own corrections. Do not rewrite its editing value.
    // Exposed for the debug A/B comparison; Android acceptance is still needed.
    super.autocorrect = false,
  }) : super(
         onFieldSubmitted: onSubmitted,
         maxLengthEnforcement:
             MaxLengthEnforcement.truncateAfterCompositionEnds,
         enableSuggestions: true,
       );
}
