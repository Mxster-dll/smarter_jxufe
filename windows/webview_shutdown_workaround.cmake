# flutter_inappwebview_windows 0.6.0 leaves graphics and WinRT objects alive
# past Flutter's plugin teardown, which can crash the process on exit. Build a
# patched copy of only its manager translation unit; never edit Pub's cache or
# the generated plugin list. Recheck native shutdown on dependency upgrades.
function(sjxufe_apply_webview_shutdown_workaround)
  set(plugin flutter_inappwebview_windows_plugin)
  if(NOT TARGET ${plugin})
    return()
  endif()

  get_target_property(plugin_dir ${plugin} SOURCE_DIR)
  set(manifest "${plugin_dir}/../pubspec.yaml")
  set(source "in_app_webview/in_app_webview_manager.cpp")
  set(upstream "${plugin_dir}/${source}")
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
    "${manifest}" "${upstream}")
  file(STRINGS "${manifest}" version REGEX "^version: ")
  if(NOT version STREQUAL "version: 0.6.0")
    message(WARNING "WebView exit workaround not applied to ${version}; recheck native shutdown.")
    return()
  endif()

  file(READ "${upstream}" original)
  string(REPLACE "\r\n" "\n" original "${original}")
  string(SHA256 checksum "${original}")
  if(NOT checksum STREQUAL "bf4f6f8041841af9923d20b08c3782159a3c7f5cc9e8fdb6ac8dbea57ac5b02d")
    message(FATAL_ERROR "WebView 0.6.0 manager source changed; recheck the shutdown workaround.")
  endif()

  string(REPLACE "  InAppWebViewManager::InAppWebViewManager("
    "  namespace { size_t active_manager_count = 0; }\n\n  InAppWebViewManager::InAppWebViewManager("
    patched "${original}")
  string(REPLACE "    if (!rohelper_) {"
    "    ++active_manager_count;\n    if (!rohelper_) {"
    patched "${patched}")
  string(REPLACE "    plugin = nullptr;\n  }"
    [=[    plugin = nullptr;
    // Release on the owning UI thread before the engine/COM shuts down.
    if (--active_manager_count == 0) {
      valid_ = false;
      compositor_ = nullptr;
      graphics_context_.reset();
      dispatcher_queue_controller_ = nullptr;
      rohelper_.reset();
    }
  }]=]
    patched "${patched}")

  get_target_property(sources ${plugin} SOURCES)
  list(FIND sources "${source}" source_index)
  if(source_index EQUAL -1)
    message(FATAL_ERROR "WebView manager no longer in plugin sources; recheck the shutdown workaround.")
  endif()
  set(generated "${CMAKE_CURRENT_BINARY_DIR}/webview_workaround/in_app_webview_manager.cpp")
  set(previous "")
  if(EXISTS "${generated}")
    file(READ "${generated}" previous)
  endif()
  if(NOT previous STREQUAL patched)
    file(WRITE "${generated}" "${patched}")
  endif()
  list(REMOVE_AT sources ${source_index})
  list(INSERT sources ${source_index} "${generated}")
  set_property(TARGET ${plugin} PROPERTY SOURCES "${sources}")
  target_include_directories(${plugin} PRIVATE "${plugin_dir}/in_app_webview")
endfunction()
