const std = @import("std");

// Primitive Win32 types
pub const BOOL = i32;
pub const BYTE = u8;
pub const WORD = u16;
pub const DWORD = u32;
pub const UINT = u32;
pub const INT = i32;
pub const LONG = i32;
pub const UINT32 = u32;
pub const UINT64 = u64;
pub const INT32 = i32;
pub const ULONG = u32;
pub const ATOM = u16;
pub const WCHAR = u16;
pub const HRESULT = i32;
pub const WPARAM = usize;
pub const LPARAM = isize;
pub const LRESULT = isize;
pub const COLORREF = u32;
pub const EXECUTION_STATE = DWORD;
pub const POINTER_INPUT_TYPE = DWORD;
pub const POINTER_FLAGS = UINT32;
pub const PEN_FLAGS = UINT32;
pub const PEN_MASK = UINT32;
pub const TOUCH_FLAGS = UINT32;
pub const TOUCH_MASK = UINT32;
pub const DPI_AWARENESS_CONTEXT = ?*anyopaque;

pub const HANDLE = *anyopaque;
pub const HWND = *anyopaque;
pub const HINSTANCE = *anyopaque;
pub const HMODULE = *anyopaque;
pub const HDC = *anyopaque;
pub const HCURSOR = *anyopaque;
pub const HICON = *anyopaque;
pub const HBRUSH = *anyopaque;
pub const HMENU = *anyopaque;
pub const HMONITOR = *anyopaque;
pub const HIMC = *anyopaque;
pub const HDROP = *anyopaque;
pub const HGLOBAL = *anyopaque;
pub const HKL = *anyopaque;
pub const HRAWINPUT = *anyopaque;
pub const FARPROC = *const anyopaque;

pub const WNDPROC = *const fn (hwnd: HWND, msg: UINT, wparam: WPARAM, lparam: LPARAM) callconv(.winapi) LRESULT;

pub const FALSE: BOOL = 0;
pub const TRUE: BOOL = 1;

// Sentinel handles
pub const INVALID_HANDLE_VALUE: HANDLE = std.os.windows.INVALID_HANDLE_VALUE;
pub const HWND_MESSAGE: HWND = @ptrFromInt(@as(usize, @bitCast(@as(isize, -3))));
pub const HWND_TOP: ?HWND = null;
pub const DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2: DPI_AWARENESS_CONTEXT = @ptrFromInt(@as(usize, @bitCast(@as(isize, -4))));

// Class styles
pub const CS_VREDRAW: UINT = 0x0001;
pub const CS_HREDRAW: UINT = 0x0002;
pub const CS_OWNDC: UINT = 0x0020;

// Window styles
pub const WS_OVERLAPPED: DWORD = 0x00000000;
pub const WS_POPUP: DWORD = 0x80000000;
pub const WS_VISIBLE: DWORD = 0x10000000;
pub const WS_DISABLED: DWORD = 0x08000000;
pub const WS_CLIPSIBLINGS: DWORD = 0x04000000;
pub const WS_CLIPCHILDREN: DWORD = 0x02000000;
pub const WS_MAXIMIZE: DWORD = 0x01000000;
pub const WS_CAPTION: DWORD = 0x00C00000;
pub const WS_BORDER: DWORD = 0x00800000;
pub const WS_SYSMENU: DWORD = 0x00080000;
pub const WS_THICKFRAME: DWORD = 0x00040000;
pub const WS_MINIMIZEBOX: DWORD = 0x00020000;
pub const WS_MAXIMIZEBOX: DWORD = 0x00010000;
pub const WS_OVERLAPPEDWINDOW: DWORD = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX;

// Extended window styles
pub const WS_EX_TOOLWINDOW: DWORD = 0x00000080;
pub const WS_EX_APPWINDOW: DWORD = 0x00040000;
pub const WS_EX_NOACTIVATE: DWORD = 0x08000000;
pub const WS_EX_NOREDIRECTIONBITMAP: DWORD = 0x00200000;

pub const CW_USEDEFAULT: INT = @bitCast(@as(u32, 0x80000000));

// GetWindowLongPtr / SetWindowLongPtr indices
pub const GWL_STYLE: INT = -16;
pub const GWL_EXSTYLE: INT = -20;
pub const GWLP_USERDATA: INT = -21;
pub const GWLP_HWNDPARENT: INT = -8;

// ShowWindow commands
pub const SW_HIDE: INT = 0;
pub const SW_SHOWNORMAL: INT = 1;
pub const SW_SHOWMINIMIZED: INT = 2;
pub const SW_SHOWMAXIMIZED: INT = 3;
pub const SW_SHOWNOACTIVATE: INT = 4;
pub const SW_SHOW: INT = 5;
pub const SW_RESTORE: INT = 9;

// SetWindowPos flags
pub const SWP_NOSIZE: UINT = 0x0001;
pub const SWP_NOMOVE: UINT = 0x0002;
pub const SWP_NOZORDER: UINT = 0x0004;
pub const SWP_NOACTIVATE: UINT = 0x0010;
pub const SWP_FRAMECHANGED: UINT = 0x0020;
pub const SWP_SHOWWINDOW: UINT = 0x0040;
pub const SWP_NOOWNERZORDER: UINT = 0x0200;

// PeekMessage flags
pub const PM_NOREMOVE: UINT = 0x0000;
pub const PM_REMOVE: UINT = 0x0001;

// Window messages
pub const WM_DESTROY: UINT = 0x0002;
pub const WM_MOVE: UINT = 0x0003;
pub const WM_SIZE: UINT = 0x0005;
pub const WM_ACTIVATE: UINT = 0x0006;
pub const WM_SETFOCUS: UINT = 0x0007;
pub const WM_KILLFOCUS: UINT = 0x0008;
pub const WM_ENABLE: UINT = 0x000A;
pub const WM_PAINT: UINT = 0x000F;
pub const WM_CLOSE: UINT = 0x0010;
pub const WM_QUIT: UINT = 0x0012;
pub const WM_ERASEBKGND: UINT = 0x0014;
pub const WM_SETCURSOR: UINT = 0x0020;
pub const WM_GETMINMAXINFO: UINT = 0x0024;
pub const WM_NCCREATE: UINT = 0x0081;
pub const WM_NCCALCSIZE: UINT = 0x0083;
pub const WM_INPUT: UINT = 0x00FF;
pub const WM_KEYDOWN: UINT = 0x0100;
pub const WM_KEYUP: UINT = 0x0101;
pub const WM_CHAR: UINT = 0x0102;
pub const WM_SYSKEYDOWN: UINT = 0x0104;
pub const WM_SYSKEYUP: UINT = 0x0105;
pub const WM_IME_STARTCOMPOSITION: UINT = 0x010D;
pub const WM_IME_ENDCOMPOSITION: UINT = 0x010E;
pub const WM_IME_COMPOSITION: UINT = 0x010F;
pub const WM_MOUSEMOVE: UINT = 0x0200;
pub const WM_LBUTTONDOWN: UINT = 0x0201;
pub const WM_LBUTTONUP: UINT = 0x0202;
pub const WM_RBUTTONDOWN: UINT = 0x0204;
pub const WM_RBUTTONUP: UINT = 0x0205;
pub const WM_MBUTTONDOWN: UINT = 0x0207;
pub const WM_MBUTTONUP: UINT = 0x0208;
pub const WM_MOUSEWHEEL: UINT = 0x020A;
pub const WM_XBUTTONDOWN: UINT = 0x020B;
pub const WM_XBUTTONUP: UINT = 0x020C;
pub const WM_MOUSEHWHEEL: UINT = 0x020E;
pub const WM_ENTERSIZEMOVE: UINT = 0x0231;
pub const WM_EXITSIZEMOVE: UINT = 0x0232;
pub const WM_DROPFILES: UINT = 0x0233;
pub const WM_POINTERUPDATE: UINT = 0x0245;
pub const WM_POINTERDOWN: UINT = 0x0246;
pub const WM_POINTERUP: UINT = 0x0247;
pub const WM_POINTERENTER: UINT = 0x0249;
pub const WM_POINTERLEAVE: UINT = 0x024A;
pub const WM_POINTERCAPTURECHANGED: UINT = 0x024C;
pub const WM_MOUSELEAVE: UINT = 0x02A3;
pub const WM_DPICHANGED: UINT = 0x02E0;

// WM_SIZE wParam values
pub const SIZE_RESTORED: WPARAM = 0;
pub const SIZE_MINIMIZED: WPARAM = 1;
pub const SIZE_MAXIMIZED: WPARAM = 2;

// WM_ACTIVATE wParam low word
pub const WA_INACTIVE: WORD = 0;

// WM_SETCURSOR hit-test
pub const HTCLIENT: WORD = 1;

// WM_XBUTTON
pub const XBUTTON1: WORD = 0x0001;
pub const XBUTTON2: WORD = 0x0002;

// TrackMouseEvent
pub const TME_LEAVE: DWORD = 0x00000002;

// MonitorFromWindow
pub const MONITOR_DEFAULTTONEAREST: DWORD = 2;

// Standard cursors (MAKEINTRESOURCEW)
pub const IDC_ARROW: [*:0]align(1) const WCHAR = makeIntResourceW(32512);
pub const IDC_IBEAM: [*:0]align(1) const WCHAR = makeIntResourceW(32513);
pub const IDC_WAIT: [*:0]align(1) const WCHAR = makeIntResourceW(32514);
pub const IDC_CROSS: [*:0]align(1) const WCHAR = makeIntResourceW(32515);
pub const IDC_SIZENWSE: [*:0]align(1) const WCHAR = makeIntResourceW(32642);
pub const IDC_SIZENESW: [*:0]align(1) const WCHAR = makeIntResourceW(32643);
pub const IDC_SIZEWE: [*:0]align(1) const WCHAR = makeIntResourceW(32644);
pub const IDC_SIZENS: [*:0]align(1) const WCHAR = makeIntResourceW(32645);
pub const IDC_SIZEALL: [*:0]align(1) const WCHAR = makeIntResourceW(32646);
pub const IDC_NO: [*:0]align(1) const WCHAR = makeIntResourceW(32648);
pub const IDC_HAND: [*:0]align(1) const WCHAR = makeIntResourceW(32649);
pub const IDC_APPSTARTING: [*:0]align(1) const WCHAR = makeIntResourceW(32650);

// Clipboard
pub const CF_UNICODETEXT: UINT = 13;
pub const GMEM_MOVEABLE: UINT = 0x0002;

// Raw input
pub const HID_USAGE_PAGE_GENERIC: WORD = 0x01;
pub const HID_USAGE_GENERIC_MOUSE: WORD = 0x02;
pub const RIDEV_INPUTSINK: DWORD = 0x00000100;
pub const RIDEV_REMOVE: DWORD = 0x00000001;
pub const RID_INPUT: UINT = 0x10000003;
pub const RIM_TYPEMOUSE: DWORD = 0;
pub const MOUSE_MOVE_RELATIVE: WORD = 0x00;

// Power / idle inhibition
pub const ES_SYSTEM_REQUIRED: EXECUTION_STATE = 0x00000001;
pub const ES_DISPLAY_REQUIRED: EXECUTION_STATE = 0x00000002;
pub const ES_CONTINUOUS: EXECUTION_STATE = 0x80000000;

// Pointer input types
pub const PT_POINTER: POINTER_INPUT_TYPE = 1;
pub const PT_TOUCH: POINTER_INPUT_TYPE = 2;
pub const PT_PEN: POINTER_INPUT_TYPE = 3;

// Pointer / pen flags
pub const POINTER_FLAG_CANCELED: POINTER_FLAGS = 0x00008000;
pub const POINTER_FLAG_FIRSTBUTTON: POINTER_FLAGS = 0x00000010;
pub const POINTER_FLAG_SECONDBUTTON: POINTER_FLAGS = 0x00000020;
pub const POINTER_FLAG_THIRDBUTTON: POINTER_FLAGS = 0x00000040;
pub const PEN_FLAG_BARREL: PEN_FLAGS = 0x00000001;
pub const PEN_FLAG_ERASER: PEN_FLAGS = 0x00000004;
pub const PEN_MASK_PRESSURE: PEN_MASK = 0x00000001;
pub const PEN_MASK_TILT_X: PEN_MASK = 0x00000004;
pub const PEN_MASK_TILT_Y: PEN_MASK = 0x00000008;

// IME constants
pub const GCS_COMPSTR: DWORD = 0x0008;
pub const GCS_CURSORPOS: DWORD = 0x0080;
pub const GCS_RESULTSTR: DWORD = 0x0800;
pub const CFS_POINT: DWORD = 0x0002;
pub const CFS_EXCLUDE: DWORD = 0x0080;
pub const CFS_CANDIDATEPOS: DWORD = 0x0040;

// MapVirtualKeyW
pub const MAPVK_VSC_TO_VK_EX: UINT = 3;

// Virtual keys
pub const VK_BACK: UINT = 0x08;
pub const VK_TAB: UINT = 0x09;
pub const VK_RETURN: UINT = 0x0D;
pub const VK_SHIFT: UINT = 0x10;
pub const VK_CONTROL: UINT = 0x11;
pub const VK_MENU: UINT = 0x12;
pub const VK_CAPITAL: UINT = 0x14;
pub const VK_ESCAPE: UINT = 0x1B;
pub const VK_SPACE: UINT = 0x20;
pub const VK_PRIOR: UINT = 0x21;
pub const VK_NEXT: UINT = 0x22;
pub const VK_END: UINT = 0x23;
pub const VK_HOME: UINT = 0x24;
pub const VK_LEFT: UINT = 0x25;
pub const VK_UP: UINT = 0x26;
pub const VK_RIGHT: UINT = 0x27;
pub const VK_DOWN: UINT = 0x28;
pub const VK_INSERT: UINT = 0x2D;
pub const VK_DELETE: UINT = 0x2E;
pub const VK_LWIN: UINT = 0x5B;
pub const VK_RWIN: UINT = 0x5C;
pub const VK_NUMPAD0: UINT = 0x60;
pub const VK_NUMPAD9: UINT = 0x69;
pub const VK_MULTIPLY: UINT = 0x6A;
pub const VK_ADD: UINT = 0x6B;
pub const VK_SUBTRACT: UINT = 0x6D;
pub const VK_DECIMAL: UINT = 0x6E;
pub const VK_DIVIDE: UINT = 0x6F;
pub const VK_F1: UINT = 0x70;
pub const VK_F12: UINT = 0x7B;
pub const VK_NUMLOCK: UINT = 0x90;
pub const VK_SCROLL: UINT = 0x91;
pub const VK_LSHIFT: UINT = 0xA0;
pub const VK_RSHIFT: UINT = 0xA1;
pub const VK_LCONTROL: UINT = 0xA2;
pub const VK_RCONTROL: UINT = 0xA3;
pub const VK_LMENU: UINT = 0xA4;
pub const VK_RMENU: UINT = 0xA5;
pub const VK_OEM_1: UINT = 0xBA; // ;:
pub const VK_OEM_PLUS: UINT = 0xBB; // =+
pub const VK_OEM_COMMA: UINT = 0xBC; // ,<
pub const VK_OEM_MINUS: UINT = 0xBD; // -_
pub const VK_OEM_PERIOD: UINT = 0xBE; // .>
pub const VK_OEM_2: UINT = 0xBF; // /?
pub const VK_OEM_3: UINT = 0xC0; // `~
pub const VK_OEM_4: UINT = 0xDB; // [{
pub const VK_OEM_5: UINT = 0xDC; // \|
pub const VK_OEM_6: UINT = 0xDD; // ]}
pub const VK_OEM_7: UINT = 0xDE; // '"

// GDI / System colors
pub const COLOR_WINDOW: usize = 5;
pub const BI_RGB: DWORD = 0;
pub const DIB_RGB_COLORS: UINT = 0;
pub const SRCCOPY: DWORD = 0x00CC0020;

// Helpers
pub fn makeIntResourceW(id: u16) [*:0]align(1) const WCHAR {
    return @ptrFromInt(@as(usize, id));
}

pub inline fn loWord(v: usize) WORD {
    return @truncate(v);
}

pub inline fn hiWord(v: usize) WORD {
    return @truncate(v >> 16);
}

pub inline fn getXLParam(lp: LPARAM) i32 {
    const u: usize = @bitCast(lp);
    return @as(i16, @bitCast(loWord(u)));
}

pub inline fn getYLParam(lp: LPARAM) i32 {
    const u: usize = @bitCast(lp);
    return @as(i16, @bitCast(hiWord(u)));
}

pub inline fn getWheelDeltaWParam(wp: WPARAM) i16 {
    return @bitCast(hiWord(wp));
}

pub inline fn getXButtonWParam(wp: WPARAM) WORD {
    return hiWord(wp);
}

pub inline fn getPointerIdWParam(wp: WPARAM) UINT32 {
    return loWord(wp);
}

// Structs
pub const POINT = extern struct {
    x: LONG = 0,
    y: LONG = 0,
};

pub const RECT = extern struct {
    left: LONG = 0,
    top: LONG = 0,
    right: LONG = 0,
    bottom: LONG = 0,
};

pub const WNDCLASSEXW = extern struct {
    cbSize: UINT = @sizeOf(WNDCLASSEXW),
    style: UINT = 0,
    lpfnWndProc: WNDPROC,
    cbClsExtra: INT = 0,
    cbWndExtra: INT = 0,
    hInstance: ?HINSTANCE = null,
    hIcon: ?HICON = null,
    hCursor: ?HCURSOR = null,
    hbrBackground: ?HBRUSH = null,
    lpszMenuName: ?[*:0]const WCHAR = null,
    lpszClassName: [*:0]const WCHAR,
    hIconSm: ?HICON = null,
};

pub const MSG = extern struct {
    hwnd: ?HWND = null,
    message: UINT = 0,
    wParam: WPARAM = 0,
    lParam: LPARAM = 0,
    time: DWORD = 0,
    pt: POINT = .{},
};

pub const PAINTSTRUCT = extern struct {
    hdc: ?HDC = null,
    fErase: BOOL = 0,
    rcPaint: RECT = .{},
    fRestore: BOOL = 0,
    fIncUpdate: BOOL = 0,
    rgbReserved: [32]BYTE = @splat(0),
};

pub const MINMAXINFO = extern struct {
    ptReserved: POINT = .{},
    ptMaxSize: POINT = .{},
    ptMaxPosition: POINT = .{},
    ptMinTrackSize: POINT = .{},
    ptMaxTrackSize: POINT = .{},
};

pub const WINDOWPLACEMENT = extern struct {
    length: UINT = @sizeOf(WINDOWPLACEMENT),
    flags: UINT = 0,
    showCmd: UINT = 0,
    ptMinPosition: POINT = .{},
    ptMaxPosition: POINT = .{},
    rcNormalPosition: RECT = .{},
};

pub const MONITORINFO = extern struct {
    cbSize: DWORD = @sizeOf(MONITORINFO),
    rcMonitor: RECT = .{},
    rcWork: RECT = .{},
    dwFlags: DWORD = 0,
};

pub const CREATESTRUCTW = extern struct {
    lpCreateParams: ?*anyopaque = null,
    hInstance: ?HINSTANCE = null,
    hMenu: ?HMENU = null,
    hwndParent: ?HWND = null,
    cy: INT = 0,
    cx: INT = 0,
    y: INT = 0,
    x: INT = 0,
    style: LONG = 0,
    lpszName: ?[*:0]const WCHAR = null,
    lpszClass: ?[*:0]const WCHAR = null,
    dwExStyle: DWORD = 0,
};

pub const WINDOWPOS = extern struct {
    hwnd: ?HWND = null,
    hwndInsertAfter: ?HWND = null,
    x: INT = 0,
    y: INT = 0,
    cx: INT = 0,
    cy: INT = 0,
    flags: UINT = 0,
};

pub const NCCALCSIZE_PARAMS = extern struct {
    rgrc: [3]RECT = .{ .{}, .{}, .{} },
    lppos: ?*WINDOWPOS = null,
};

pub const TRACKMOUSEEVENT = extern struct {
    cbSize: DWORD = @sizeOf(TRACKMOUSEEVENT),
    dwFlags: DWORD = 0,
    hwndTrack: ?HWND = null,
    dwHoverTime: DWORD = 0,
};

pub const RAWINPUTDEVICE = extern struct {
    usUsagePage: WORD = 0,
    usUsage: WORD = 0,
    dwFlags: DWORD = 0,
    hwndTarget: ?HWND = null,
};

pub const RAWINPUTHEADER = extern struct {
    dwType: DWORD = 0,
    dwSize: DWORD = 0,
    hDevice: ?HANDLE = null,
    wParam: WPARAM = 0,
};

pub const RAWMOUSE = extern struct {
    usFlags: WORD = 0,
    _union: extern union {
        ulButtons: ULONG,
        buttons: extern struct {
            usButtonFlags: WORD,
            usButtonData: WORD,
        },
    } = .{ .ulButtons = 0 },
    ulRawButtons: ULONG = 0,
    lLastX: LONG = 0,
    lLastY: LONG = 0,
    ulExtraInformation: ULONG = 0,
};

pub const RAWINPUT = extern struct {
    header: RAWINPUTHEADER = .{},
    data: extern union {
        mouse: RAWMOUSE,
        _pad: [24]BYTE,
    } = .{ .mouse = .{} },
};

pub const POINTER_INFO = extern struct {
    pointerType: POINTER_INPUT_TYPE = 0,
    pointerId: UINT32 = 0,
    frameId: UINT32 = 0,
    pointerFlags: POINTER_FLAGS = 0,
    sourceDevice: ?HANDLE = null,
    hwndTarget: ?HWND = null,
    ptPixelLocation: POINT = .{},
    ptHimetricLocation: POINT = .{},
    ptPixelLocationRaw: POINT = .{},
    ptHimetricLocationRaw: POINT = .{},
    dwTime: DWORD = 0,
    historyCount: UINT32 = 0,
    InputData: INT32 = 0,
    dwKeyStates: DWORD = 0,
    PerformanceCount: UINT64 = 0,
    ButtonChangeType: INT32 = 0,
};

pub const POINTER_TOUCH_INFO = extern struct {
    pointerInfo: POINTER_INFO = .{},
    touchFlags: TOUCH_FLAGS = 0,
    touchMask: TOUCH_MASK = 0,
    rcContact: RECT = .{},
    rcContactRaw: RECT = .{},
    orientation: UINT32 = 0,
    pressure: UINT32 = 0,
};

pub const POINTER_PEN_INFO = extern struct {
    pointerInfo: POINTER_INFO = .{},
    penFlags: PEN_FLAGS = 0,
    penMask: PEN_MASK = 0,
    pressure: UINT32 = 0,
    rotation: UINT32 = 0,
    tiltX: INT32 = 0,
    tiltY: INT32 = 0,
};

pub const COMPOSITIONFORM = extern struct {
    dwStyle: DWORD = 0,
    ptCurrentPos: POINT = .{},
    rcArea: RECT = .{},
};

pub const CANDIDATEFORM = extern struct {
    dwIndex: DWORD = 0,
    dwStyle: DWORD = 0,
    ptCurrentPos: POINT = .{},
    rcArea: RECT = .{},
};

pub const MARGINS = extern struct {
    cxLeftWidth: INT = 0,
    cxRightWidth: INT = 0,
    cyTopHeight: INT = 0,
    cyBottomHeight: INT = 0,
};

pub const BITMAPINFOHEADER = extern struct {
    biSize: DWORD = @sizeOf(BITMAPINFOHEADER),
    biWidth: LONG = 0,
    biHeight: LONG = 0,
    biPlanes: WORD = 1,
    biBitCount: WORD = 32,
    biCompression: DWORD = BI_RGB,
    biSizeImage: DWORD = 0,
    biXPelsPerMeter: LONG = 0,
    biYPelsPerMeter: LONG = 0,
    biClrUsed: DWORD = 0,
    biClrImportant: DWORD = 0,
};

pub const BITMAPINFO = extern struct {
    bmiHeader: BITMAPINFOHEADER = .{},
    bmiColors: [1]DWORD = .{0},
};

// kernel32
pub extern "kernel32" fn GetModuleHandleW(lpModuleName: ?[*:0]const WCHAR) callconv(.winapi) ?HMODULE;
pub extern "kernel32" fn LoadLibraryW(lpLibFileName: [*:0]const WCHAR) callconv(.winapi) ?HMODULE;
pub extern "kernel32" fn FreeLibrary(hLibModule: HMODULE) callconv(.winapi) BOOL;
pub extern "kernel32" fn GetProcAddress(hModule: HMODULE, lpProcName: [*:0]const u8) callconv(.winapi) ?FARPROC;
pub extern "kernel32" fn GlobalAlloc(uFlags: UINT, dwBytes: usize) callconv(.winapi) ?HGLOBAL;
pub extern "kernel32" fn GlobalLock(hMem: HGLOBAL) callconv(.winapi) ?*anyopaque;
pub extern "kernel32" fn GlobalUnlock(hMem: HGLOBAL) callconv(.winapi) BOOL;
pub extern "kernel32" fn GlobalSize(hMem: HGLOBAL) callconv(.winapi) usize;
pub extern "kernel32" fn GlobalFree(hMem: HGLOBAL) callconv(.winapi) ?HGLOBAL;
pub extern "kernel32" fn SetThreadExecutionState(esFlags: EXECUTION_STATE) callconv(.winapi) EXECUTION_STATE;

// user32
pub extern "user32" fn RegisterClassExW(lpwcx: *const WNDCLASSEXW) callconv(.winapi) ATOM;
pub extern "user32" fn UnregisterClassW(lpClassName: [*:0]const WCHAR, hInstance: ?HINSTANCE) callconv(.winapi) BOOL;
pub extern "user32" fn CreateWindowExW(
    dwExStyle: DWORD,
    lpClassName: [*:0]const WCHAR,
    lpWindowName: [*:0]const WCHAR,
    dwStyle: DWORD,
    x: INT,
    y: INT,
    nWidth: INT,
    nHeight: INT,
    hWndParent: ?HWND,
    hMenu: ?HMENU,
    hInstance: ?HINSTANCE,
    lpParam: ?*anyopaque,
) callconv(.winapi) ?HWND;
pub extern "user32" fn DestroyWindow(hWnd: HWND) callconv(.winapi) BOOL;
pub extern "user32" fn DefWindowProcW(hWnd: HWND, msg: UINT, wParam: WPARAM, lParam: LPARAM) callconv(.winapi) LRESULT;
pub extern "user32" fn GetMessageW(lpMsg: *MSG, hWnd: ?HWND, wMsgFilterMin: UINT, wMsgFilterMax: UINT) callconv(.winapi) BOOL;
pub extern "user32" fn PeekMessageW(lpMsg: *MSG, hWnd: ?HWND, wMsgFilterMin: UINT, wMsgFilterMax: UINT, wRemoveMsg: UINT) callconv(.winapi) BOOL;
pub extern "user32" fn TranslateMessage(lpMsg: *const MSG) callconv(.winapi) BOOL;
pub extern "user32" fn DispatchMessageW(lpMsg: *const MSG) callconv(.winapi) LRESULT;
pub extern "user32" fn PostQuitMessage(nExitCode: INT) callconv(.winapi) void;
pub extern "user32" fn ShowWindow(hWnd: HWND, nCmdShow: INT) callconv(.winapi) BOOL;
pub extern "user32" fn EnableWindow(hWnd: HWND, bEnable: BOOL) callconv(.winapi) BOOL;
pub extern "user32" fn SetWindowPos(hWnd: HWND, hWndInsertAfter: ?HWND, x: INT, y: INT, cx: INT, cy: INT, uFlags: UINT) callconv(.winapi) BOOL;
pub extern "user32" fn GetClientRect(hWnd: HWND, lpRect: *RECT) callconv(.winapi) BOOL;
pub extern "user32" fn GetWindowRect(hWnd: HWND, lpRect: *RECT) callconv(.winapi) BOOL;
pub extern "user32" fn AdjustWindowRectEx(lpRect: *RECT, dwStyle: DWORD, bMenu: BOOL, dwExStyle: DWORD) callconv(.winapi) BOOL;
pub extern "user32" fn ClientToScreen(hWnd: HWND, lpPoint: *POINT) callconv(.winapi) BOOL;
pub extern "user32" fn ScreenToClient(hWnd: HWND, lpPoint: *POINT) callconv(.winapi) BOOL;
pub extern "user32" fn SetWindowTextW(hWnd: HWND, lpString: [*:0]const WCHAR) callconv(.winapi) BOOL;
pub extern "user32" fn GetWindowLongPtrW(hWnd: HWND, nIndex: INT) callconv(.winapi) isize;
pub extern "user32" fn SetWindowLongPtrW(hWnd: HWND, nIndex: INT, dwNewLong: isize) callconv(.winapi) isize;
pub extern "user32" fn GetWindowPlacement(hWnd: HWND, lpwndpl: *WINDOWPLACEMENT) callconv(.winapi) BOOL;
pub extern "user32" fn SetWindowPlacement(hWnd: HWND, lpwndpl: *const WINDOWPLACEMENT) callconv(.winapi) BOOL;
pub extern "user32" fn MonitorFromWindow(hWnd: HWND, dwFlags: DWORD) callconv(.winapi) ?HMONITOR;
pub extern "user32" fn GetMonitorInfoW(hMonitor: HMONITOR, lpmi: *MONITORINFO) callconv(.winapi) BOOL;
pub extern "user32" fn IsZoomed(hWnd: HWND) callconv(.winapi) BOOL;
pub extern "user32" fn InvalidateRect(hWnd: HWND, lpRect: ?*const RECT, bErase: BOOL) callconv(.winapi) BOOL;
pub extern "user32" fn BeginPaint(hWnd: HWND, lpPaint: *PAINTSTRUCT) callconv(.winapi) ?HDC;
pub extern "user32" fn EndPaint(hWnd: HWND, lpPaint: *const PAINTSTRUCT) callconv(.winapi) BOOL;
pub extern "user32" fn GetDC(hWnd: ?HWND) callconv(.winapi) ?HDC;
pub extern "user32" fn ReleaseDC(hWnd: ?HWND, hDC: HDC) callconv(.winapi) INT;
pub extern "user32" fn SetForegroundWindow(hWnd: HWND) callconv(.winapi) BOOL;
pub extern "user32" fn BringWindowToTop(hWnd: HWND) callconv(.winapi) BOOL;
pub extern "user32" fn LoadCursorW(hInstance: ?HINSTANCE, lpCursorName: [*:0]align(1) const WCHAR) callconv(.winapi) ?HCURSOR;
pub extern "user32" fn SetCursor(hCursor: ?HCURSOR) callconv(.winapi) ?HCURSOR;
pub extern "user32" fn ClipCursor(lpRect: ?*const RECT) callconv(.winapi) BOOL;
pub extern "user32" fn SetCursorPos(x: INT, y: INT) callconv(.winapi) BOOL;
pub extern "user32" fn SetCapture(hWnd: HWND) callconv(.winapi) ?HWND;
pub extern "user32" fn ReleaseCapture() callconv(.winapi) BOOL;
pub extern "user32" fn TrackMouseEvent(lpEventTrack: *TRACKMOUSEEVENT) callconv(.winapi) BOOL;
pub extern "user32" fn GetKeyState(nVirtKey: INT) callconv(.winapi) i16;
pub extern "user32" fn GetKeyboardState(lpKeyState: *[256]BYTE) callconv(.winapi) BOOL;
pub extern "user32" fn GetKeyboardLayout(idThread: DWORD) callconv(.winapi) ?HKL;
pub extern "user32" fn MapVirtualKeyW(uCode: UINT, uMapType: UINT) callconv(.winapi) UINT;
pub extern "user32" fn ToUnicodeEx(
    wVirtKey: UINT,
    wScanCode: UINT,
    lpKeyState: *const [256]BYTE,
    pwszBuff: [*]WCHAR,
    cchBuff: INT,
    wFlags: UINT,
    dwhkl: ?HKL,
) callconv(.winapi) INT;
pub extern "user32" fn RegisterRawInputDevices(pRawInputDevices: [*]const RAWINPUTDEVICE, uiNumDevices: UINT, cbSize: UINT) callconv(.winapi) BOOL;
pub extern "user32" fn GetRawInputData(
    hRawInput: HRAWINPUT,
    uiCommand: UINT,
    pData: ?*anyopaque,
    pcbSize: *UINT,
    cbSizeHeader: UINT,
) callconv(.winapi) UINT;
pub extern "user32" fn OpenClipboard(hWndNewOwner: ?HWND) callconv(.winapi) BOOL;
pub extern "user32" fn CloseClipboard() callconv(.winapi) BOOL;
pub extern "user32" fn EmptyClipboard() callconv(.winapi) BOOL;
pub extern "user32" fn SetClipboardData(uFormat: UINT, hMem: ?HGLOBAL) callconv(.winapi) ?HANDLE;
pub extern "user32" fn GetClipboardData(uFormat: UINT) callconv(.winapi) ?HGLOBAL;
pub extern "user32" fn EnumClipboardFormats(format: UINT) callconv(.winapi) UINT;
pub extern "user32" fn RegisterClipboardFormatW(lpszFormat: [*:0]const WCHAR) callconv(.winapi) UINT;
pub extern "user32" fn GetClipboardFormatNameW(format: UINT, lpszFormatName: [*]WCHAR, cchMaxCount: INT) callconv(.winapi) INT;
pub extern "user32" fn IsClipboardFormatAvailable(format: UINT) callconv(.winapi) BOOL;

// gdi32
pub extern "gdi32" fn GdiFlush() callconv(.winapi) BOOL;
pub extern "gdi32" fn StretchDIBits(
    hdc: HDC,
    xDest: INT,
    yDest: INT,
    DestWidth: INT,
    DestHeight: INT,
    xSrc: INT,
    ySrc: INT,
    SrcWidth: INT,
    SrcHeight: INT,
    lpBits: ?*const anyopaque,
    lpbmi: *const BITMAPINFO,
    iUsage: UINT,
    rop: DWORD,
) callconv(.winapi) INT;

// shell32
pub extern "shell32" fn DragAcceptFiles(hWnd: HWND, fAccept: BOOL) callconv(.winapi) void;
pub extern "shell32" fn DragQueryFileW(hDrop: HDROP, iFile: UINT, lpszFile: ?[*]WCHAR, cch: UINT) callconv(.winapi) UINT;
pub extern "shell32" fn DragFinish(hDrop: HDROP) callconv(.winapi) void;

// imm32
pub extern "imm32" fn ImmGetContext(hWnd: HWND) callconv(.winapi) ?HIMC;
pub extern "imm32" fn ImmReleaseContext(hWnd: HWND, hIMC: HIMC) callconv(.winapi) BOOL;
pub extern "imm32" fn ImmGetCompositionStringW(hIMC: HIMC, dwIndex: DWORD, lpBuf: ?*anyopaque, dwBufLen: DWORD) callconv(.winapi) LONG;
pub extern "imm32" fn ImmSetCompositionWindow(hIMC: HIMC, lpCompForm: *const COMPOSITIONFORM) callconv(.winapi) BOOL;
pub extern "imm32" fn ImmSetCandidateWindow(hIMC: HIMC, lpCandidate: *const CANDIDATEFORM) callconv(.winapi) BOOL;

/// Runtime-loaded Windows 10/11 optional APIs with safe null fallbacks.
pub const OptionalApi = struct {
    dwmapi_module: ?HMODULE = null,

    SetProcessDpiAwarenessContext: ?*const fn (value: DPI_AWARENESS_CONTEXT) callconv(.winapi) BOOL = null,
    GetDpiForWindow: ?*const fn (hwnd: HWND) callconv(.winapi) UINT = null,
    EnableNonClientDpiScaling: ?*const fn (hwnd: HWND) callconv(.winapi) BOOL = null,
    AdjustWindowRectExForDpi: ?*const fn (lpRect: *RECT, dwStyle: DWORD, bMenu: BOOL, dwExStyle: DWORD, dpi: UINT) callconv(.winapi) BOOL = null,
    GetPointerInfo: ?*const fn (pointerId: UINT32, pointerInfo: *POINTER_INFO) callconv(.winapi) BOOL = null,
    GetPointerTouchInfo: ?*const fn (pointerId: UINT32, touchInfo: *POINTER_TOUCH_INFO) callconv(.winapi) BOOL = null,
    GetPointerPenInfo: ?*const fn (pointerId: UINT32, penInfo: *POINTER_PEN_INFO) callconv(.winapi) BOOL = null,
    DwmExtendFrameIntoClientArea: ?*const fn (hwnd: HWND, pMarInset: *const MARGINS) callconv(.winapi) HRESULT = null,
    DwmSetWindowAttribute: ?*const fn (hwnd: HWND, dwAttribute: DWORD, pvAttribute: *const anyopaque, cbAttribute: DWORD) callconv(.winapi) HRESULT = null,

    pub fn load() OptionalApi {
        var self: OptionalApi = .{};
        if (GetModuleHandleW(std.unicode.utf8ToUtf16LeStringLiteral("user32.dll"))) |user32| {
            self.SetProcessDpiAwarenessContext = loadFn(user32, "SetProcessDpiAwarenessContext", @TypeOf(self.SetProcessDpiAwarenessContext));
            self.GetDpiForWindow = loadFn(user32, "GetDpiForWindow", @TypeOf(self.GetDpiForWindow));
            self.EnableNonClientDpiScaling = loadFn(user32, "EnableNonClientDpiScaling", @TypeOf(self.EnableNonClientDpiScaling));
            self.AdjustWindowRectExForDpi = loadFn(user32, "AdjustWindowRectExForDpi", @TypeOf(self.AdjustWindowRectExForDpi));
            self.GetPointerInfo = loadFn(user32, "GetPointerInfo", @TypeOf(self.GetPointerInfo));
            self.GetPointerTouchInfo = loadFn(user32, "GetPointerTouchInfo", @TypeOf(self.GetPointerTouchInfo));
            self.GetPointerPenInfo = loadFn(user32, "GetPointerPenInfo", @TypeOf(self.GetPointerPenInfo));
        }
        if (LoadLibraryW(std.unicode.utf8ToUtf16LeStringLiteral("dwmapi.dll"))) |dwm| {
            self.dwmapi_module = dwm;
            self.DwmExtendFrameIntoClientArea = loadFn(dwm, "DwmExtendFrameIntoClientArea", @TypeOf(self.DwmExtendFrameIntoClientArea));
            self.DwmSetWindowAttribute = loadFn(dwm, "DwmSetWindowAttribute", @TypeOf(self.DwmSetWindowAttribute));
        }
        return self;
    }

    pub fn unload(self: *OptionalApi) void {
        if (self.dwmapi_module) |m| {
            _ = FreeLibrary(m);
            self.dwmapi_module = null;
        }
    }

    fn loadFn(module: HMODULE, name: [*:0]const u8, comptime OptFn: type) OptFn {
        const proc = GetProcAddress(module, name) orelse return null;
        return @ptrCast(@alignCast(proc));
    }
};

// UTF-8 <-> UTF-16LE conversion helpers
pub fn utf8ToUtf16Z(allocator: std.mem.Allocator, utf8: []const u8) ![:0]u16 {
    return std.unicode.utf8ToUtf16LeAllocZ(allocator, utf8);
}

pub fn utf16ToUtf8(allocator: std.mem.Allocator, utf16: []const u16) ![]u8 {
    return std.unicode.utf16LeToUtf8Alloc(allocator, utf16);
}
