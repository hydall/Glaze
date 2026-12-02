#pragma once

#include <d3d11.h>

// Force-included only in flutter_inappwebview's capture-device source. In
// software mode the PixelBuffer bridge can read WARP frames without sharing
// a texture with Flutter's graphics adapter.
inline HRESULT WINAPI CreateGlazeWebViewCaptureDevice(
    IDXGIAdapter* adapter, D3D_DRIVER_TYPE type, HMODULE software,
    UINT flags, const D3D_FEATURE_LEVEL* levels, UINT level_count, UINT sdk,
    ID3D11Device** device, D3D_FEATURE_LEVEL* level,
    ID3D11DeviceContext** context) {
  wchar_t enabled[2] = {};
  if (!adapter && type == D3D_DRIVER_TYPE_HARDWARE &&
      GetEnvironmentVariableW(L"GLAZE_WEBVIEW_SOFTWARE_CAPTURE", enabled, 2) == 1 &&
      enabled[0] == L'1') {
    type = D3D_DRIVER_TYPE_WARP;
    flags &= ~D3D11_CREATE_DEVICE_VIDEO_SUPPORT;
  }
  return D3D11CreateDevice(adapter, type, software, flags, levels, level_count,
                           sdk, device, level, context);
}

#define D3D11CreateDevice CreateGlazeWebViewCaptureDevice
