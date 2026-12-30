{{flutter_js}}
{{flutter_build_config}}
window.tellHost = (scene, text) => {
  if (parent !== window) parent.postMessage({demo:'sjxufe',scene,text}, location.origin);
};
window.listenHost = callback => addEventListener('message', e => {
  if (e.origin === location.origin && e.source === parent && e.data?.demo === 'sjxufe'
      && typeof e.data.action === 'string') callback(e.data.action);
});
_flutter.loader.load({config:{canvasKitBaseUrl:'canvaskit/',canvasKitVariant:'full',fontFallbackBaseUrl:'assets/'}});
