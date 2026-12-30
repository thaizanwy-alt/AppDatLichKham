{{flutter_js}}
{{flutter_build_config}}

// MedAI ships Roboto for its Vietnamese UI. Constrain CanvasKit fallback
// lookups to that asset too. The engine adds the requested font to the
// fragment, which is never transmitted to the server.
_flutter.loader.load({
  config: {
    fontFallbackBaseUrl: new URL(
      'assets/assets/auth/roboto-regular.ttf#', document.baseURI
    ).href
  }
}).catch(function (err) {
  if (window.__medaiBootError) window.__medaiBootError(String(err));
  throw err;
});
