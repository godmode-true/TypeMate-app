/************************************************************************
 * @description Use Microsoft Edge WebView2 control in ahk.
 * @author thqby
 * @date 2025/04/29
 * @version 2.0.5
 * @webview2version 1.0.2903.40
 * @see {@link https://www.nuget.org/packages/Microsoft.Web.WebView2/ nuget package}
 * @see {@link https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/ API Reference}
 ***********************************************************************/

class WebView2 {
	static create(hwnd := -3, callback?, createdEnvironment := 0, dataDir := '', edgeRuntime := '', options := 0, dllPathOrFuncPtr := 'WebView2Loader.dll') {
		p := createdEnvironment ? createdEnvironment.CreateCoreWebView2ControllerAsync(hwnd) :
			this.CreateControllerAsync(hwnd, options, dataDir, edgeRuntime, dllPathOrFuncPtr)
		if !IsSet(callback)
			return p.await()
		p.then(callback)
	}
	/**
	 * create Edge WebView2 control.
	 * @param {Integer} hwnd the hwnd of Gui or Control.
	 * @param {$DirPath} dataDir User data folder.
	 * @param {$DirPath} edgeRuntime The path of Edge Runtime or Edge(dev..) Bin.
	 * @param {WebView2.EnvironmentOptions} options The environment options of Edge.
	 * @param {$FilePath | Integer} dllPathOrFuncPtr The path of `WebView2Loader.dll` or function address of `CreateCoreWebView2EnvironmentWithOptions`.
	 * @returns {Promise<WebView2.Controller>}
	 */
	static CreateControllerAsync(hwnd := -3, options := 0, dataDir := '', edgeRuntime := '', dllPathOrFuncPtr := 'WebView2Loader.dll') {
		return this.CreateEnvironmentAsync(options, dataDir, edgeRuntime, dllPathOrFuncPtr)
			.then(r => r.CreateCoreWebView2ControllerAsync(hwnd))
	}

	/**
	 * create Edge WebView2 Environment.
	 * @param {WebView2.EnvironmentOptions} options The environment options of Edge.
	 * @param {$DirPath} dataDir User data folder.
	 * @param {$DirPath} edgeRuntime The path of Edge Runtime or Edge(dev..) Bin.
	 * @param {$FilePath | Integer} dllPathOrFuncPtr The path of `WebView2Loader.dll` or function address of `CreateCoreWebView2EnvironmentWithOptions`.
	 * @returns {Promise<WebView2.Environment>}
	 */
	static CreateEnvironmentAsync(options := 0, dataDir := '', edgeRuntime := '', dllPathOrFuncPtr := 'WebView2Loader.dll') {
		static loaderFunctions := Map()
		if !(dllPathOrFuncPtr is Integer) {
			if !FileExist(dllPathOrFuncPtr) && FileExist(t := A_LineFile '\..\' (A_PtrSize * 8) 'bit\WebView2Loader.dll')
				dllPathOrFuncPtr := t
			if !loaderFunctions.Has(dllPathOrFuncPtr) {
				; Keep the module loaded while the environment and its asynchronous callbacks are alive.
				loader := DllCall('LoadLibraryW', 'str', dllPathOrFuncPtr, 'ptr')
				if !loader
					throw OSError(A_LastError, 'LoadLibraryW', dllPathOrFuncPtr)
				createEnvironment := DllCall('GetProcAddress', 'ptr', loader, 'astr', 'CreateCoreWebView2EnvironmentWithOptions', 'ptr')
				if !createEnvironment {
					errorCode := A_LastError
					DllCall('FreeLibrary', 'ptr', loader)
					throw OSError(errorCode, 'GetProcAddress', dllPathOrFuncPtr)
				}
				loaderFunctions[dllPathOrFuncPtr] := createEnvironment
			}
			dllPathOrFuncPtr := loaderFunctions[dllPathOrFuncPtr]
		}
		if !edgeRuntime {
			ver := '0.0.0.0'
			for root in [EnvGet('ProgramFiles(x86)'), A_AppData '\..\Local']
				loop files root '\Microsoft\EdgeWebView\Application\*', 'D'
					if RegExMatch(A_LoopFilePath, '\\([\d.]+)$', &m) && VerCompare(m[1], ver) > 0
						edgeRuntime := A_LoopFileFullPath, ver := m[1]
		}
		if options && !(options is this.EnvironmentOptions) {
			if !options.HasOwnProp('TargetCompatibleBrowserVersion')
				options.TargetCompatibleBrowserVersion := ver
			options := this.EnvironmentOptions(options)
		}
		DllCall(dllPathOrFuncPtr, 'str', edgeRuntime,
			'str', dataDir || RegExReplace(A_AppData, 'Roaming$', 'Local\Microsoft\Edge\User Data'), 'ptr', options,
			'ptr', this.AsyncHandler(&p, this.Environment), 'hresult')
		return p
	}

	/**
	 * @param {$FilePath} filePath
	 * @param {'r'|'w'|'rw'} mode
	 * - `r`, read-only mode, fails if the file doesn't exist.
	 * - `w`, read-write mode, creates a new file, overwriting any existing file.
	 * - `rw`, read-write mode, creates a new file if the file doesn't exist.
	 * @returns {WebView2.Stream}
	 */
	static CreateFileStream(filePath, mode := 'r') {
		DllCall('shlwapi\SHCreateStreamOnFileEx', 'wstr', filePath, 'uint',
			InStr(mode, 'w') && (!InStr(mode, 'r') || !FileExist(filePath) ? 0x1002 : 2),
			'uint', 128, 'int', 0, 'ptr', 0, 'ptr*', s := this.Stream(), 'hresult')
		return s
	}

	/**
	 * @param {Integer | Buffer} ptr
	 * @param {Integer} size
	 * @returns {WebView2.Stream}
	 */
	static CreateMemStream(ptr := 0, size := 0) {
		(s := this.Stream()).Ptr := DllCall('shlwapi\SHCreateMemStream', 'ptr', ptr,
			'uint', size || ptr && ptr.Size, 'ptr')
		return s
	}

	/**
	 * @param {String} text
	 * @param {String} encoding
	 * @returns {WebView2.Stream}
	 */
	static CreateTextStream(text, encoding := 'utf-8') {
		if encoding = 'utf-16'
			return this.CreateMemStream(StrPtr(text), StrLen(text) << 1)
		StrPut(text, buf := Buffer(StrPut(text, encoding) - 1), encoding)
		return this.CreateMemStream(buf)
	}

	/**
	 * @param {VarRef<Promise>} p
	 * @returns {WebView2.Handler}
	 */
	static AsyncHandler(&p, wrapper := 0) {
		p := Promise(executor.Bind(&ret, wrapper))
		return ret
		static executor(&ret, type, resolve, reject) {
			(ret := WebView2.Handler(handler, 3 - !type)).reject := reject
			ret.resolve := type && type !== Integer ? r => resolve(type(r)) : resolve
		}
		static handler(this, err, result := '') {
			this := ObjFromPtrAddRef(NumGet(this, A_PtrSize, 'ptr'))
			if err && (!result || err !== 0x80070057)
				(this.reject)(OSError(err))
			else
				(this.resolve)(result)
		}
	}

	/**
	 * @param {(sender, args)=>void} invoke 
	 * @param cls Subclass of WebView2.Base
	 * @param ea WebView2.xxxxEnventArgs
	 * @returns {WebView2.Handler} 
	 */
	static TypedHandler(invoke, cls, ea := 0) {
		e := WebView2.Handler(handler)
		e.invoke := invoke, e.cls := cls, e.ea := ea || v => v
		return e
		static handler(this, sender, args) {
			this := ObjFromPtrAddRef(NumGet(this, A_PtrSize, 'ptr'))
			(this.invoke)((this.cls)(sender), (this.ea)(args))
		}
	}

	; Interfaces Base class
	class Base {
		static Prototype.Ptr := 0
		/**
		 * Some interfaces with inheritance have different addresses for their objects.
		 * Incorrect use of methods that do not exist in the interface will cause the program to crash.
		 * For example, the object addresses for `FrameInfo` and `FrameInfo2` are different.
		 * By specifying the default IID, the interface is automatically queried when these objects are returned.
		 */
		static DefaultIID {
			set {
				this.Prototype.DefineProp('Ptr', { set: QueryInterface })
				QueryInterface(this, ptr) {
					if !ptr
						return
					obj := ComObjQuery(ptr, Value)
					if ptr !== nptr := ComObjValue(obj)
						ObjRelease(ptr), ObjAddRef(ptr := nptr)
					this.DefineProp('Ptr', { value: ptr })
				}
			}
		}
		; Re-implement the add_ method and automatically convert the ahk function into a delegate in webview2.
		static __New() {
			pthis := ObjPtr(this)
			for k in (proto := this.Prototype).OwnProps() {
				if SubStr(k, 1, 4) !== 'add_'
					continue
				if ObjHasOwnProp(WebView2, ea := SubStr(k, 5) 'EventArgs') ||
					ObjHasOwnProp(WebView2, ea := StrReplace(ea, 'Frame'))
					ea := WebView2.%ea%
				else ea := 0
				proto.DefineProp(k, { call: add_handler.Bind(proto.%k%, pthis, ea) })
			}
			static add_handler(method, pcls, ea, this, handler) {
				if !IsInteger(handler) && !(handler is WebView2.Handler) {
					if !HasMethod(handler, , 2)
						throw TypeError('Handler function requires 2 parameters.')
					handler := WebView2.TypedHandler(handler, ObjFromPtrAddRef(pcls), ea)
				}
				return method(this, handler)
			}
		}
		__New(ptr := 0) => ptr && (ObjAddRef(ptr), this.Ptr := ptr)
		__Delete() => (ptr := this.ptr) && ObjRelease(ptr)
		__Call(Name, Params) {
			if HasMethod(this, Name 'Async')
				return this.%Name%Async(Params*).await()
			if HasMethod(this, 'add_' Name)
				return { ptr: this.ptr, __Delete: this.remove_%Name%.Bind(, this.add_%Name%(Params[1])) }
			throw MethodError('This value of type "' this.__Class '" has no method named "' Name '".', -1)
		}
		/**
		 * Convert the object to another interface.
		 * @param {Class} cls A subclass of WebView2.base
		 * @param {String} iid
		 */
		as(cls, iid?) {
			ptr := ComObjValue(obj := ComObjQuery(this, iid ?? cls.IID))
			if ptr == this.Ptr
				ObjSetBase(this, cls.Prototype)
			else if this is cls
				ObjRelease(this.Ptr), ObjAddRef(this.Ptr := ptr)
			else return cls(ptr)
			return this
		}
		/**
		 * By default, an object in webview2 can be encapsulated as multiple different ahk objects,
		 * with independent properties. By calling this method, you can get its unique object in ahk.
		 * @returns {this}
		 */
		unique() {
			static caches := Map()
			if ptr := caches.Get(this.Ptr, 0)
				return ObjFromPtrAddRef(ptr)
			if ptr := this.Ptr {
				caches[ptr] := ObjPtr(this)
				cache := { Ptr: ptr, __Delete: this => caches.Delete(this.Ptr) }
				this.DefineProp('unique', { call: (this) => (cache, this) })
			}
			return this
		}
	}
	class List extends WebView2.Base {
		;@lint-disable class-non-dynamic-member-check
		__Item[index] => this.GetValueAtIndex(index)
		__Enum(n) {
			if n = 1
				return (n := this.Count, i := 0, (&v) => i < n ? (v := this.GetValueAtIndex(i++), true) : false)
			return (n := this.Count, i := 0, (&k, &v, *) => i < n ? (v := this.GetValueAtIndex(k := i++), true) : false)
		}
	}

	;#region WebView2 Interfaces
	class AcceleratorKeyPressedEventArgs extends WebView2.Base {
		static IID := '{9f760f8a-fb79-42be-9990-7b56900fa9c7}'
		KeyEventKind => (ComCall(3, this, 'int*', &keyEventKind := 0), keyEventKind)	; COREWEBVIEW2_KEY_EVENT_KIND
		VirtualKey => (ComCall(4, this, 'uint*', &virtualKey := 0), virtualKey)
		KeyEventLParam => (ComCall(5, this, 'int*', &lParam := 0), lParam)
		PhysicalKeyStatus => (ComCall(6, this, 'ptr*', physicalKeyStatus := WebView2.PHYSICAL_KEY_STATUS()), physicalKeyStatus)	; COREWEBVIEW2_PHYSICAL_KEY_STATUS
		Handled {
			get => (ComCall(7, this, 'int*', &handled := 0), handled)
			set => ComCall(8, this, 'int', Value)
		}

		static IID_2 := '{03b2c8c8-7799-4e34-bd66-ed26aa85f2bf}'
		IsBrowserAcceleratorKeyEnabled {
			get => (ComCall(9, this, 'int*', &value := 0), value)
			set => ComCall(10, this, 'int', Value)
		}
	}
	class BasicAuthenticationRequestedEventArgs extends WebView2.Base {
		static IID := '{ef05516f-d897-4f9e-b672-d8e2307a3fb0}'
		Uri => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Challenge => (ComCall(4, this, 'ptr*', &challenge := 0), CoTaskMem_String(challenge))
		Response => (ComCall(5, this, 'ptr*', response := WebView2.BasicAuthenticationResponse()), response)
		Cancel {
			get => (ComCall(6, this, 'int*', &cancel := 0), cancel)
			set => ComCall(7, this, 'int', Value)
		}
		GetDeferral() => (ComCall(8, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
	}
	class BasicAuthenticationResponse extends WebView2.Base {
		UserName {
			get => (ComCall(3, this, 'ptr*', &userName := 0), CoTaskMem_String(userName))
			set => ComCall(4, this, 'wstr', Value)
		}
		Password {
			get => (ComCall(5, this, 'ptr*', &password := 0), CoTaskMem_String(password))
			set => ComCall(6, this, 'wstr', Value)
		}
	}
	class BrowserExtension extends WebView2.Base {
		static IID := '{7EF7FFA0-FAC5-462C-B189-3D9EDBE575DA}'
		Id => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Name => (ComCall(4, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		/** @returns {Promise<void>} */
		RemoveAsync() => (ComCall(5, this, 'ptr', WebView2.AsyncHandler(&p)), p)
		IsEnabled => (ComCall(6, this, 'int*', &value := 0), value)
		/** @returns {Promise<void>} */
		EnableAsync(isEnabled) => (ComCall(7, this, 'int', isEnabled, 'ptr', WebView2.AsyncHandler(&p)), p)
	}
	class BrowserExtensionList extends WebView2.List {
		static IID := '{2EF3D2DC-BD5F-4F4D-90AF-FD67798F0C2F}'
		Count => (ComCall(3, this, 'uint*', &count := 0), count)
		GetValueAtIndex(index) => (ComCall(4, this, 'uint', index, 'ptr*', extension := WebView2.BrowserExtension()), extension)
	}
	class BrowserProcessExitedEventArgs extends WebView2.Base {
		static IID := '{1f00663f-af8c-4782-9cdd-dd01c52e34cb}'
		BrowserProcessExitKind => (ComCall(3, this, 'int*', &browserProcessExitKind := 0), browserProcessExitKind)	; COREWEBVIEW2_BROWSER_PROCESS_EXIT_KIND
		BrowserProcessId => (ComCall(4, this, 'uint*', &value := 0), value)
	}
	class Certificate extends WebView2.Base {
		static IID := '{C5FB2FCE-1CAC-4AEE-9C79-5ED0362EAAE0}'
		Subject => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Issuer => (ComCall(4, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		ValidFrom => (ComCall(5, this, 'double*', &value := 0), value)
		ValidTo => (ComCall(6, this, 'double*', &value := 0), value)
		DerEncodedSerialNumber => (ComCall(7, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		DisplayName => (ComCall(8, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		ToPemEncoding() => (ComCall(9, this, 'ptr*', &pemEncodedData := 0), CoTaskMem_String(pemEncodedData))
		PemEncodedIssuerCertificateChain => (ComCall(10, this, 'ptr*', value := WebView2.StringCollection()), value)
	}
	class CompositionController extends WebView2.Base {
		static IID := '{3df9b733-b9ae-4a15-86b4-eb9ee9826469}'
		RootVisualTarget {
			get => (ComCall(3, this, 'ptr*', &target := 0), ComValue(0xd, target))
			set => ComCall(4, this, 'ptr', Value)
		}
		SendMouseInput(eventKind, virtualKeys, mouseData, point) => ComCall(5, this, 'int', eventKind, 'int', virtualKeys, 'uint', mouseData, 'int64', point)
		SendPointerInput(eventKind, pointerInfo) => ComCall(6, this, 'int', eventKind, 'ptr', pointerInfo)	; ICoreWebView2PointerInfo
		Cursor => (ComCall(7, this, 'ptr*', &cursor := 0), cursor)
		SystemCursorId => (ComCall(8, this, 'uint*', &systemCursorId := 0), systemCursorId)
		/** @param {(sender: WebView2.CompositionController, args: IUnknown) => void} eventHandler */
		add_CursorChanged(eventHandler) => (ComCall(9, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2CursorChangedEventHandler
		remove_CursorChanged(token) => ComCall(10, this, 'int64', token)

		static IID_2 := '{0b6a3d24-49cb-4806-ba20-b5e0734a7b26}'
		AutomationProvider => (ComCall(11, this, 'ptr*', &provider := 0), ComValue(0xd, provider))

		static IID_3 := '{9570570e-4d76-4361-9ee1-f04d0dbdfb1e}'
		DragEnter(dataObject, keyState, point, peffect) => ComCall(12, this, 'ptr', dataObject, 'uint', keyState, 'int64', point, 'ptr', peffect)
		DragLeave() => ComCall(13, this)
		DragOver(keyState, point, peffect) => ComCall(14, this, 'uint', keyState, 'int64', point, 'ptr', peffect)
		Drop(dataObject, keyState, point, peffect) => ComCall(15, this, 'ptr', dataObject, 'uint', keyState, 'int64', point, 'ptr', peffect)

		static IID_4 := '{7C367B9B-3D2B-450F-9E58-D61A20F486AA}'
		GetNonClientRegionAtPoint(point) => (ComCall(16, this, 'int64', point, 'int*', &value := 0), value)	; COREWEBVIEW2_NON_CLIENT_REGION_KIND
		QueryNonClientRegion(kind) => (ComCall(17, this, 'int', kind, 'ptr*', rects := WebView2.RegionRectCollectionView()), rects)
		/** @param {(sender: WebView2.CompositionController, args: WebView2.NonClientRegionChangedEventArgs) => void} eventHandler */
		add_NonClientRegionChanged(eventHandler) => (ComCall(18, this, 'ptr', eventHandler, 'int64*', &token := 0), token)
		remove_NonClientRegionChanged(token) => ComCall(19, this, 'int64', token)
	}
	class Controller extends WebView2.Base {
		static IID := '{4d00c0d1-9434-4eb6-8078-8697a560334f}'
		Fill() {
			if !this.ptr
				return
			DllCall('user32\GetClientRect', 'ptr', this.ParentWindow, 'ptr', RECT := Buffer(16))
			this.Bounds := RECT
			return this
		}
		IsVisible {
			get => (ComCall(3, this, 'int*', &isVisible := 0), isVisible)
			set => ComCall(4, this, 'int', Value)
		}
		Bounds {
			get => (ComCall(5, this, 'ptr', bounds := WebView2.RECT()), bounds)
			set => A_PtrSize = 8 ? ComCall(6, this, 'ptr', Value) : ComCall(6, this, 'int64', NumGet(Value, 'int64'), 'int64', NumGet(Value, 8, 'int64'))
		}
		ZoomFactor {
			get => (ComCall(7, this, 'double*', &zoomFactor := 0), zoomFactor)
			set => ComCall(8, this, 'double', Value)
		}
		/** @param {(sender: WebView2.Controller, args: IUnknown) => void} eventHandler */
		add_ZoomFactorChanged(eventHandler) => (ComCall(9, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2ZoomFactorChangedEventHandler
		remove_ZoomFactorChanged(token) => ComCall(10, this, 'int64', token)
		SetBoundsAndZoomFactor(bounds, zoomFactor) => (A_PtrSize = 8 ? ComCall(11, this, 'ptr', bounds, 'double', zoomFactor) : ComCall(11, this, 'int64', NumGet(bounds, 'int64'), 'int64', NumGet(bounds, 8, 'int64'), 'double', zoomFactor))
		MoveFocus(reason) => ComCall(12, this, 'int', reason)
		/** @param {(sender: WebView2.Controller, args: WebView2.MoveFocusRequestedEventArgs) => void} eventHandler */
		add_MoveFocusRequested(eventHandler) => (ComCall(13, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2MoveFocusRequestedEventHandler
		remove_MoveFocusRequested(token) => ComCall(14, this, 'int64', token)
		/** @param {(sender: WebView2.Controller, args: IUnknown) => void} eventHandler */
		add_GotFocus(eventHandler) => (ComCall(15, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FocusChangedEventHandler
		remove_GotFocus(token) => ComCall(16, this, 'int64', token)
		/** @param {(sender: WebView2.Controller, args: IUnknown) => void} eventHandler */
		add_LostFocus(eventHandler) => (ComCall(17, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FocusChangedEventHandler
		remove_LostFocus(token) => ComCall(18, this, 'int64', token)
		/** @param {(sender: WebView2.Controller, args: WebView2.AcceleratorKeyPressedEventArgs) => void} eventHandler */
		add_AcceleratorKeyPressed(eventHandler) => (ComCall(19, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2AcceleratorKeyPressedEventHandler
		remove_AcceleratorKeyPressed(token) => ComCall(20, this, 'int64', token)
		ParentWindow {
			get => (ComCall(21, this, 'ptr*', &parentWindow := 0), parentWindow)
			set => ComCall(22, this, 'ptr', Value)
		}
		NotifyParentWindowPositionChanged() => ComCall(23, this)
		Close() => ComCall(24, this)
		CoreWebView2 => (ComCall(25, this, 'ptr*', coreWebView2 := WebView2.Core()), coreWebView2)

		static IID_2 := '{c979903e-d4ca-4228-92eb-47ee3fa96eab}'
		DefaultBackgroundColor {
			get => (ComCall(26, this, 'uint*', &backgroundColor := 0), backgroundColor)
			set => ComCall(27, this, 'uint', Value)
		}

		static IID_3 := '{f9614724-5d2b-41dc-aef7-73d62b51543b}'
		RasterizationScale {
			get => (ComCall(28, this, 'double*', &scale := 0), scale)
			set => ComCall(29, this, 'double', Value)
		}
		ShouldDetectMonitorScaleChanges {
			get => (ComCall(30, this, 'int*', &value := 0), value)
			set => ComCall(31, this, 'int', Value)
		}
		/** @param {(sender: WebView2.Controller, args: IUnknown) => void} eventHandler */
		add_RasterizationScaleChanged(eventHandler) => (ComCall(32, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2RasterizationScaleChangedEventHandler
		remove_RasterizationScaleChanged(token) => ComCall(33, this, 'int64', token)
		BoundsMode {
			get => (ComCall(34, this, 'int*', &boundsMode := 0), boundsMode)	; COREWEBVIEW2_BOUNDS_MODE
			set => ComCall(35, this, 'int', Value)
		}

		static IID_4 := '{97d418d5-a426-4e49-a151-e1a10f327d9e}'
		AllowExternalDrop {
			get => (ComCall(36, this, 'int*', &value := 0), value)
			set => ComCall(37, this, 'int', Value)
		}
	}
	class ControllerOptions extends WebView2.Base {
		static IID := '{12aae616-8ccb-44ec-bcb3-eb1831881635}'
		ProfileName {
			get => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
			set => ComCall(4, this, 'wstr', Value)
		}
		IsInPrivateModeEnabled {
			get => (ComCall(5, this, 'int*', &value := 0), value)
			set => ComCall(6, this, 'int', Value)
		}

		static IID_2 := '{06c991d8-9e7e-11ed-a8fc-0242ac120002}'
		ScriptLocale {
			get => (ComCall(7, this, 'ptr*', &value := 0), CoTaskMem_String(value))
			set => ComCall(8, this, 'wstr', Value)
		}
	}
	class ContentLoadingEventArgs extends WebView2.Base {
		static IID := '{0c8a1275-9b6b-4901-87ad-70df25bafa6e}'
		IsErrorPage => (ComCall(3, this, 'int*', &isErrorPage := 0), isErrorPage)
		NavigationId => (ComCall(4, this, 'int64*', &navigationId := 0), navigationId)
	}
	class ContextMenuItem extends WebView2.Base {
		static IID := '{7aed49e3-a93f-497a-811c-749c6b6b6c65}'
		Name => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Label => (ComCall(4, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		CommandId => (ComCall(5, this, 'int*', &value := 0), value)
		ShortcutKeyDescription => (ComCall(6, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Icon => (ComCall(7, this, 'ptr*', value := WebView2.Stream()), value)
		Kind => (ComCall(8, this, 'int*', &value := 0), value)
		IsEnabled {
			set => ComCall(9, this, 'int', Value)
			get => (ComCall(10, this, 'int*', &value := 0), value)
		}
		IsChecked {
			set => ComCall(11, this, 'int', Value)
			get => (ComCall(12, this, 'int*', &value := 0), value)
		}
		Children => (ComCall(13, this, 'ptr*', value := WebView2.ContextMenuItemCollection()), value)
		/** @param {(sender: WebView2.ContextMenuItem, args: IUnknown) => void} eventHandler */
		add_CustomItemSelected(eventHandler) => (ComCall(14, this, 'ptr', eventHandler, 'int64*', &token := 0), token)
		remove_CustomItemSelected(token) => ComCall(15, this, 'int64', token)
	}
	class ContextMenuItemCollection extends WebView2.List {
		static IID := '{f562a2f5-c415-45cf-b909-d4b7c1e276d3}'
		Count => (ComCall(3, this, 'uint*', &value := 0), value)
		GetValueAtIndex(index) => (ComCall(4, this, 'uint', index, 'ptr*', value := WebView2.ContextMenuItem()), value)
		RemoveValueAtIndex(index) => ComCall(5, this, 'uint', index)
		InsertValueAtIndex(index, value) => ComCall(6, this, 'uint', index, 'ptr', value)
	}
	class ContextMenuRequestedEventArgs extends WebView2.Base {
		static IID := '{a1d309ee-c03f-11eb-8529-0242ac130003}'
		MenuItems => (ComCall(3, this, 'ptr*', value := WebView2.ContextMenuItemCollection()), value)
		ContextMenuTarget => (ComCall(4, this, 'ptr*', value := WebView2.ContextMenuTarget()), value)
		Location => (ComCall(5, this, 'int64*', &value := 0), value)
		SelectedCommandId {
			set => ComCall(6, this, 'int', Value)
			get => (ComCall(7, this, 'int*', &value := 0), value)
		}
		Handled {
			set => ComCall(8, this, 'int', Value)
			get => (ComCall(9, this, 'int*', &value := 0), value)
		}
		GetDeferral() => (ComCall(10, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
	}
	class ContextMenuTarget extends WebView2.Base {
		static IID := '{b8611d99-eed6-4f3f-902c-a198502ad472}'
		Kind => (ComCall(3, this, 'int*', &value := 0), value)	; COREWEBVIEW2_CONTEXT_MENU_TARGET_KIND
		IsEditable => (ComCall(4, this, 'int*', &value := 0), value)
		IsRequestedForMainFrame => (ComCall(5, this, 'int*', &value := 0), value)
		PageUri => (ComCall(6, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		FrameUri => (ComCall(7, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		HasLinkUri => (ComCall(8, this, 'int*', &value := 0), value)
		LinkUri => (ComCall(9, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		HasLinkText => (ComCall(10, this, 'int*', &value := 0), value)
		LinkText => (ComCall(11, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		HasSourceUri => (ComCall(12, this, 'int*', &value := 0), value)
		SourceUri => (ComCall(13, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		HasSelection => (ComCall(14, this, 'int*', &value := 0), value)
		Selection => (ComCall(15, this, 'ptr*', &value := 0), CoTaskMem_String(value))
	}
	class Cookie extends WebView2.Base {
		static IID := '{AD26D6BE-1486-43E6-BF87-A2034006CA21}'
		Name => (ComCall(3, this, 'ptr*', &name := 0), CoTaskMem_String(name))
		Value {
			get => (ComCall(4, this, 'ptr*', &value := 0), CoTaskMem_String(value))
			set => ComCall(5, this, 'wstr', Value)
		}
		Domain => (ComCall(6, this, 'ptr*', &domain := 0), CoTaskMem_String(domain))
		Path => (ComCall(7, this, 'ptr*', &path := 0), CoTaskMem_String(path))
		Expires {
			get => (ComCall(8, this, 'double*', &expires := 0), expires)
			set => ComCall(9, this, 'double', Value)
		}
		IsHttpOnly {
			get => (ComCall(10, this, 'int*', &isHttpOnly := 0), isHttpOnly)
			set => ComCall(11, this, 'int', Value)
		}
		SameSite {
			get => (ComCall(12, this, 'int*', &sameSite := 0), sameSite)	; COREWEBVIEW2_COOKIE_SAME_SITE_KIND
			set => ComCall(13, this, 'int', Value)
		}
		IsSecure {
			get => (ComCall(14, this, 'int*', &isSecure := 0), isSecure)
			set => ComCall(15, this, 'int', Value)
		}
		IsSession => (ComCall(16, this, 'int*', &isSession := 0), isSession)
	}
	class CookieList extends WebView2.List {
		static IID := '{F7F6F714-5D2A-43C6-9503-346ECE02D186}'
		Count => (ComCall(3, this, 'uint*', &count := 0), count)
		GetValueAtIndex(index) => (ComCall(4, this, 'uint', index, 'ptr*', cookie := WebView2.Cookie()), cookie)
	}
	class CookieManager extends WebView2.Base {
		static IID := '{177CD9E7-B6F5-451A-94A0-5D7A3A4C4141}'
		CreateCookie(name, value, domain, path) => (ComCall(3, this, 'wstr', name, 'wstr', value, 'wstr', domain, 'wstr', path, 'ptr*', cookie := WebView2.Cookie()), cookie)
		CopyCookie(cookieParam) => (ComCall(4, this, 'ptr', cookieParam, 'ptr*', cookie := WebView2.Cookie()), cookie)	; ICoreWebView2Cookie
		/** @returns {Promise<WebView2.CookieList>} */
		GetCookiesAsync(uri) => (ComCall(5, this, 'wstr', uri, 'ptr', WebView2.AsyncHandler(&p, WebView2.CookieList)), p)
		AddOrUpdateCookie(cookie) => ComCall(6, this, 'ptr', cookie)	; ICoreWebView2Cookie
		DeleteCookie(cookie) => ComCall(7, this, 'ptr', cookie)	; ICoreWebView2Cookie
		DeleteCookies(name, uri) => ComCall(8, this, 'wstr', name, 'wstr', uri)
		DeleteCookiesWithDomainAndPath(name, domain, path) => ComCall(9, this, 'wstr', name, 'wstr', domain, 'wstr', path)
		DeleteAllCookies() => ComCall(10, this)
	}
	class Core extends WebView2.Base {
		static IID := '{76eceacb-0462-4d94-ac83-423a6793775e}'
		/**
		 * - Add global variable `ahk = chrome.webview.hostObjects`.
		 * - Add `call(method='call',...args)` method for `KnownRemoteProxy` objects.
		 * - Add `get(prop='__Item',...args)` method for `KnownRemoteProxy` objects.
		 * - Add `set(prop='__Item',...args,val)` method for `KnownRemoteProxy` objects.
		 * - Add `then` method for `KnownRemoteProxy` objects.
		 * #### Compared with the original invoking method
		 * ```javascript
		 * let asyncArr = await ahk.arrayObj, syncArr = ahk.sync.arrayObj
		 * // call obj's method
		 * await asyncArr.call('Push',1,2,3)	// new
		 * await asyncArr.Push(asyncArr,1,2,3)	// original
		 * // get obj's non-existent property
		 * syncArr.get('non_existent')	// new, undefined
		 * syncArr.non_existent		// original, Proxy(function)
		 * // get obj's property without params
		 * syncArr.get('Length')	// new
		 * syncArr.Length		// original
		 * // set obj's property without params
		 * syncArr.set('Length',2)	// new
		 * syncArr.Length = 2	// original
		 * // get obj's dynamic property with params
		 * syncArr.get(null,2)	// new
		 * syncArr.GetOwnPropDesc(syncArr.Base,'__Item').Get(syncArr,2)	// original
		 * // set obj's dynamic property with params
		 * syncArr.set(null,2,0)	// new
		 * syncArr.GetOwnPropDesc(syncArr.Base,'__Item').Set(syncArr,0,2)	// original
		 * // await ahk's promise
		 * let p = ahk.promiseObj
		 * await p	// new
		 * await new Promise((resolve,reject) => p.Then(p,resolve,reject))	// original
		 * ```
		 */
		InjectAhkComponent() {
			static _ := !Promise.Prototype.DefineProp('then', {
				call: (this, resolve, reject) => !this.onSettled(resolve, err => reject(IsObject(err) ? err.Message : err)) })
			script := '
			(
			(function () {
				const { objectSerializer: OS, remoteMessenger: RM, remoteRefTracker: RRT } = (window.ahk = chrome.webview.hostObjects)._options;
				if (Object.hasOwn(OS, 'createKnownRemoteProxy'))
					return;
				const ahk_fns = ['call', 'get', 'set'];
				const { _serializationOptionsPropertyName: SOPN, createKnownRemoteProxy: CKRP } = OS;
				ahk._options.forceLocalProperties.push(...ahk_fns);
				OS.createKnownRemoteProxy = function (objId, thenable, sync, debugId, basis, hostKeyNames) {
					const proxy = CKRP.call(OS, objId, thenable, sync, debugId, basis, hostKeyNames);
					if (!basis && objId) {
						for (const k of ahk_fns) proxy.setLocalProperty(k, invoke.bind(proxy, k === 'call' ? 'apply' : k))
						thenable || proxy.setLocalProperty('then', then.bind(proxy));
					}
					return proxy;
				};
				function then(onfulfilled, onrejected) {
					return new Promise(async (resolve, reject) => {
						let thenable = this._debugId.at(-1) !== '\x05then()';
						try { thenable && await invoke.call(this, 'apply', '\x05then', resolve, err => reject(new Error(err))); }
						catch { thenable = false; }
						thenable || (delete this.then, resolve(this));
					}).then(onfulfilled, onrejected);
				}
				function invoke(operation, methodName, ...parameters) {
					const debugId = this._debugId.concat(operation === 'apply' ? (methodName ??= '') + '()' : methodName ||= '__item');
					if (!Object.hasOwn(this, '_resultObjectId')) {
						const promise = RM.postRequestMessage(this._remoteObjectId, methodName, operation, parameters);
						const resolve = getResult.bind(null, false, promise._callId, operation, debugId);
						return promise.then(resolve, resolve);
					}
					const callId = RM._idGenerator.getNextId();
					return getResult(true, operation, callId, debugId, RM._postRemoteProxyMessage(this._resultObjectId, methodName, {
						kind: "request", options: { operation, typedArrayIndices: RM.GetTypedArrayParametersIndices(parameters) }, parameters,
					}, callId, true));
				}
				function getResult(sync, operation, callId, debugId, rawResult) {
					const { error, has_object, result } = rawResult.parameters;
					if (error !== undefined)
						throw new Error(OS.deserialize(sync, false, debugId, error));
					if (has_object && result.hasOwnProperty(SOPN)) {
						if (operation === 'get') {
							const options = result[SOPN];
							if (options.seq_no && options.cache_able && options.groupId === 'native') {
								RRT.addSequenceId(options.seq_no), RRT._releaseObjectsCallback(RRT._maxRemoteSequenceId, options.remoteObjectId);
								delete OS._paramTracker[callId];
								return undefined;
							}
						}
						result.callId = callId;
					}
					const val = OS.deserialize(false, has_object, debugId, result);
					delete OS._paramTracker[callId];
					return val;
				}
			})();
			)'
			this.ExecuteScriptAsync(script)
			return this.AddScriptToExecuteOnDocumentCreatedAsync(script)
		}
		Settings => (ComCall(3, this, 'ptr*', settings := WebView2.Settings()), settings)
		Source => (ComCall(4, this, 'ptr*', &uri := 0), CoTaskMem_String(uri))
		Navigate(uri) => ComCall(5, this, 'wstr', uri)
		NavigateToString(htmlContent) => ComCall(6, this, 'wstr', htmlContent)
		/** @param {(sender: WebView2.Core, args: WebView2.NavigationStartingEventArgs) => void} eventHandler */
		add_NavigationStarting(eventHandler) => (ComCall(7, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2NavigationStartingEventHandler
		remove_NavigationStarting(token) => ComCall(8, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: WebView2.ContentLoadingEventArgs) => void} eventHandler */
		add_ContentLoading(eventHandler) => (ComCall(9, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2ContentLoadingEventHandler
		remove_ContentLoading(token) => ComCall(10, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: WebView2.SourceChangedEventArgs) => void} eventHandler */
		add_SourceChanged(eventHandler) => (ComCall(11, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2SourceChangedEventHandler
		remove_SourceChanged(token) => ComCall(12, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: IUnknown) => void} eventHandler */
		add_HistoryChanged(eventHandler) => (ComCall(13, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2HistoryChangedEventHandler
		remove_HistoryChanged(token) => ComCall(14, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: WebView2.NavigationCompletedEventArgs) => void} eventHandler */
		add_NavigationCompleted(eventHandler) => (ComCall(15, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2NavigationCompletedEventHandler
		remove_NavigationCompleted(token) => ComCall(16, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: WebView2.NavigationStartingEventArgs) => void} eventHandler */
		add_FrameNavigationStarting(eventHandler) => (ComCall(17, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2NavigationStartingEventHandler
		remove_FrameNavigationStarting(token) => ComCall(18, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: WebView2.NavigationCompletedEventArgs) => void} eventHandler */
		add_FrameNavigationCompleted(eventHandler) => (ComCall(19, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2NavigationCompletedEventHandler
		remove_FrameNavigationCompleted(token) => ComCall(20, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: WebView2.ScriptDialogOpeningEventArgs) => void} eventHandler */
		add_ScriptDialogOpening(eventHandler) => (ComCall(21, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2ScriptDialogOpeningEventHandler
		remove_ScriptDialogOpening(token) => ComCall(22, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: WebView2.PermissionRequestedEventArgs) => void} eventHandler */
		add_PermissionRequested(eventHandler) => (ComCall(23, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2PermissionRequestedEventHandler
		remove_PermissionRequested(token) => ComCall(24, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: WebView2.ProcessFailedEventArgs) => void} eventHandler */
		add_ProcessFailed(eventHandler) => (ComCall(25, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2ProcessFailedEventHandler
		remove_ProcessFailed(token) => ComCall(26, this, 'int64', token)
		/** @returns {Promise<String>} */
		AddScriptToExecuteOnDocumentCreatedAsync(javaScript) => (ComCall(27, this, 'wstr', javaScript, 'ptr', WebView2.AsyncHandler(&p, StrGet)), p)
		RemoveScriptToExecuteOnDocumentCreated(id) => ComCall(28, this, 'wstr', id)
		/** @returns {Promise<String>} */
		ExecuteScriptAsync(javaScript) => (ComCall(29, this, 'wstr', javaScript, 'ptr', WebView2.AsyncHandler(&p, StrGet)), p)
		/** @returns {Promise<void>} */
		CapturePreviewAsync(imageFormat, imageStream) => (ComCall(30, this, 'int', imageFormat, 'ptr', imageStream, 'ptr', WebView2.AsyncHandler(&p)), p)
		Reload() => ComCall(31, this)
		PostWebMessageAsJson(webMessageAsJson) => ComCall(32, this, 'wstr', webMessageAsJson)
		PostWebMessageAsString(webMessageAsString) => ComCall(33, this, 'wstr', webMessageAsString)
		/** @param {(sender: WebView2.Core, args: WebView2.WebMessageReceivedEventArgs) => void} eventHandler */
		add_WebMessageReceived(eventHandler) => (ComCall(34, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2WebMessageReceivedEventHandler
		remove_WebMessageReceived(token) => ComCall(35, this, 'int64', token)
		/** @returns {Promise<String>} */
		CallDevToolsProtocolMethodAsync(methodName, parametersAsJson) => (ComCall(36, this, 'wstr', methodName, 'wstr', parametersAsJson, 'ptr', WebView2.AsyncHandler(&p, StrGet)), p)
		BrowserProcessId => (ComCall(37, this, 'uint*', &value := 0), value)
		CanGoBack => (ComCall(38, this, 'int*', &canGoBack := 0), canGoBack)
		CanGoForward => (ComCall(39, this, 'int*', &canGoForward := 0), canGoForward)
		GoBack() => ComCall(40, this)
		GoForward() => ComCall(41, this)
		GetDevToolsProtocolEventReceiver(eventName) => (ComCall(42, this, 'wstr', eventName, 'ptr*', receiver := WebView2.DevToolsProtocolEventReceiver()), receiver)
		Stop() => ComCall(43, this)
		/** @param {(sender: WebView2.Core, args: WebView2.NewWindowRequestedEventArgs) => void} eventHandler */
		add_NewWindowRequested(eventHandler) => (ComCall(44, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2NewWindowRequestedEventHandler
		remove_NewWindowRequested(token) => ComCall(45, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: IUnknown) => void} eventHandler */
		add_DocumentTitleChanged(eventHandler) => (ComCall(46, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2DocumentTitleChangedEventHandler
		remove_DocumentTitleChanged(token) => ComCall(47, this, 'int64', token)
		DocumentTitle => (ComCall(48, this, 'ptr*', &title := 0), CoTaskMem_String(title))
		AddHostObjectToScript(name, object) => ComCall(49, this, 'wstr', name, 'ptr', ComVar(object))
		RemoveHostObjectFromScript(name) => ComCall(50, this, 'wstr', name)
		OpenDevToolsWindow() => ComCall(51, this)
		/** @param {(sender: WebView2.Core, args: IUnknown) => void} eventHandler */
		add_ContainsFullScreenElementChanged(eventHandler) => (ComCall(52, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2ContainsFullScreenElementChangedEventHandler
		remove_ContainsFullScreenElementChanged(token) => ComCall(53, this, 'int64', token)
		ContainsFullScreenElement => (ComCall(54, this, 'int*', &containsFullScreenElement := 0), containsFullScreenElement)
		/** @param {(sender: WebView2.Core, args: WebView2.WebResourceRequestedEventArgs) => void} eventHandler */
		add_WebResourceRequested(eventHandler) => (ComCall(55, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2WebResourceRequestedEventHandler
		remove_WebResourceRequested(token) => ComCall(56, this, 'int64', token)
		AddWebResourceRequestedFilter(uri, resourceContext) => ComCall(57, this, 'wstr', uri, 'int', resourceContext)
		RemoveWebResourceRequestedFilter(uri, resourceContext) => ComCall(58, this, 'wstr', uri, 'int', resourceContext)
		/** @param {(sender: WebView2.Core, args: IUnknown) => void} eventHandler */
		add_WindowCloseRequested(eventHandler) => (ComCall(59, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2WindowCloseRequestedEventHandler
		remove_WindowCloseRequested(token) => ComCall(60, this, 'int64', token)

		static IID_2 := '{9E8F0CF8-E670-4B5E-B2BC-73E061E3184C}'
		/** @param {(sender: WebView2.Core, args: WebView2.WebResourceResponseReceivedEventArgs) => void} eventHandler */
		add_WebResourceResponseReceived(eventHandler) => (ComCall(61, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2WebResourceResponseReceivedEventHandler
		remove_WebResourceResponseReceived(token) => ComCall(62, this, 'int64', token)
		NavigateWithWebResourceRequest(request) => ComCall(63, this, 'ptr', request)	; ICoreWebView2WebResourceRequest
		/** @param {(sender: WebView2.Core, args: WebView2.DOMContentLoadedEventArgs) => void} eventHandler */
		add_DOMContentLoaded(eventHandler) => (ComCall(64, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2DOMContentLoadedEventHandler
		remove_DOMContentLoaded(token) => ComCall(65, this, 'int64', token)
		CookieManager => (ComCall(66, this, 'ptr*', cookieManager := WebView2.CookieManager()), cookieManager)
		Environment => (ComCall(67, this, 'ptr*', environment := WebView2.Environment()), environment)

		static IID_3 := '{A0D6DF20-3B92-416D-AA0C-437A9C727857}'
		/** @returns {Promise<Integer>} */
		TrySuspendAsync() => (ComCall(68, this, 'ptr', WebView2.AsyncHandler(&p, Integer)), p)
		Resume() => ComCall(69, this)
		IsSuspended => (ComCall(70, this, 'int*', &isSuspended := 0), isSuspended)
		SetVirtualHostNameToFolderMapping(hostName, folderPath, accessKind) => ComCall(71, this, 'wstr', hostName, 'wstr', folderPath, 'int', accessKind)
		ClearVirtualHostNameToFolderMapping(hostName) => ComCall(72, this, 'wstr', hostName)

		static IID_4 := '{20d02d59-6df2-42dc-bd06-f98a694b1302}'
		/** @param {(sender: WebView2.Core, args: WebView2.FrameCreatedEventArgs) => void} eventHandler */
		add_FrameCreated(eventHandler) => (ComCall(73, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FrameCreatedEventHandler
		remove_FrameCreated(token) => ComCall(74, this, 'int64', token)
		/** @param {(sender: WebView2.Core, args: WebView2.DownloadStartingEventArgs) => void} eventHandler */
		add_DownloadStarting(eventHandler) => (ComCall(75, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2DownloadStartingEventHandler
		remove_DownloadStarting(token) => ComCall(76, this, 'int64', token)

		static IID_5 := '{bedb11b8-d63c-11eb-b8bc-0242ac130003}'
		/** @param {(sender: WebView2.Core, args: WebView2.ClientCertificateRequestedEventArgs) => void} eventHandler */
		add_ClientCertificateRequested(eventHandler) => (ComCall(77, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2ClientCertificateRequestedEventHandler
		remove_ClientCertificateRequested(token) => ComCall(78, this, 'int64', token)

		static IID_6 := '{499aadac-d92c-4589-8a75-111bfc167795}'
		OpenTaskManagerWindow() => ComCall(79, this)

		static IID_7 := '{79c24d83-09a3-45ae-9418-487f32a58740}'
		/** @returns {Promise<Integer>} */
		PrintToPdfAsync(resultFilePath, printSettings) => (ComCall(80, this, 'wstr', resultFilePath, 'ptr', printSettings, 'ptr', WebView2.AsyncHandler(&p, Integer)), p)

		static IID_8 := '{E9632730-6E1E-43AB-B7B8-7B2C9E62E094}'
		/** @param {(sender: WebView2.Core, args: IUnknown) => void} eventHandler */
		add_IsMutedChanged(eventHandler) => (ComCall(81, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2IsMutedChangedEventHandler
		remove_IsMutedChanged(token) => ComCall(82, this, 'int64', token)
		IsMuted {
			get => (ComCall(83, this, 'int*', &value := 0), value)
			set => ComCall(84, this, 'int', Value)
		}
		/** @param {(sender: WebView2.Core, args: IUnknown) => void} eventHandler */
		add_IsDocumentPlayingAudioChanged(eventHandler) => (ComCall(85, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2IsDocumentPlayingAudioChangedEventHandler
		remove_IsDocumentPlayingAudioChanged(token) => ComCall(86, this, 'int64', token)
		IsDocumentPlayingAudio => (ComCall(87, this, 'int*', &value := 0), value)

		static IID_9 := '{4d7b2eab-9fdc-468d-b998-a9260b5ed651}'
		/** @param {(sender: WebView2.Core, args: IUnknown) => void} eventHandler */
		add_IsDefaultDownloadDialogOpenChanged(eventHandler) => (ComCall(88, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2IsDefaultDownloadDialogOpenChangedEventHandler
		remove_IsDefaultDownloadDialogOpenChanged(token) => ComCall(89, this, 'int64', token)
		IsDefaultDownloadDialogOpen => (ComCall(90, this, 'int*', &value := 0), value)
		OpenDefaultDownloadDialog() => ComCall(91, this)
		CloseDefaultDownloadDialog() => ComCall(92, this)
		DefaultDownloadDialogCornerAlignment {
			get => (ComCall(93, this, 'int*', &value := 0), value)
			set => ComCall(94, this, 'int', Value)
		}
		DefaultDownloadDialogMargin {
			get => (ComCall(95, this, 'int64*', &value := 0), value)	; POINT
			set => ComCall(96, this, 'int64', Value)
		}

		static IID_10 := '{b1690564-6f5a-4983-8e48-31d1143fecdb}'
		/** @param {(sender: WebView2.Core, args: WebView2.BasicAuthenticationRequestedEventArgs) => void} eventHandler */
		add_BasicAuthenticationRequested(eventHandler) => (ComCall(97, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2BasicAuthenticationRequestedEventHandler
		remove_BasicAuthenticationRequested(token) => ComCall(98, this, 'int64', token)

		static IID_11 := '{0be78e56-c193-4051-b943-23b460c08bdb}'
		/** @returns {Promise<String>} */
		CallDevToolsProtocolMethodForSessionAsync(sessionId, methodName, parametersAsJson) => (ComCall(99, this, 'wstr', sessionId, 'wstr', methodName, 'wstr', parametersAsJson, 'ptr', WebView2.AsyncHandler(&p, StrGet)), p)
		/** @param {(sender: WebView2.Core, args: WebView2.ContextMenuRequestedEventArgs) => void} eventHandler */
		add_ContextMenuRequested(eventHandler) => (ComCall(100, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2ContextMenuRequestedEventHandler
		remove_ContextMenuRequested(token) => ComCall(101, this, 'int64', token)

		static IID_12 := '{35D69927-BCFA-4566-9349-6B3E0D154CAC}'
		/** @param {(sender: WebView2.Core, args: IUnknown) => void} eventHandler */
		add_StatusBarTextChanged(eventHandler) => (ComCall(102, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2StatusBarTextChangedEventHandler
		remove_StatusBarTextChanged(token) => ComCall(103, this, 'int64', token)
		StatusBarText => (ComCall(104, this, 'ptr*', &value := 0), CoTaskMem_String(value))

		static IID_13 := '{F75F09A8-667E-4983-88D6-C8773F315E84}'
		Profile => (ComCall(105, this, 'ptr*', value := WebView2.Profile()), value)

		static IID_14 := '{6DAA4F10-4A90-4753-8898-77C5DF534165}'
		/** @param {(sender: WebView2.Core, args: WebView2.ServerCertificateErrorDetectedEventArgs) => void} eventHandler */
		add_ServerCertificateErrorDetected(eventHandler) => (ComCall(106, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2ServerCertificateErrorDetectedEventHandler
		remove_ServerCertificateErrorDetected(token) => ComCall(107, this, 'int64', token)
		/** @returns {Promise<void>} */
		ClearServerCertificateErrorActionsAsync() => (ComCall(108, this, 'ptr', WebView2.AsyncHandler(&p)), p)

		static IID_15 := '{517B2D1D-7DAE-4A66-A4F4-10352FFB9518}'
		/** @param {(sender: WebView2.Core, args: IUnknown) => void} eventHandler */
		add_FaviconChanged(eventHandler) => (ComCall(109, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FaviconChangedEventHandler
		remove_FaviconChanged(token) => ComCall(110, this, 'int64', token)
		FaviconUri => (ComCall(111, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		/** @returns {Promise<WebView2.Stream>} */
		GetFaviconAsync(format) => (ComCall(112, this, 'int', format, 'ptr', WebView2.AsyncHandler(&p, WebView2.Stream)), p)	; COREWEBVIEW2_FAVICON_IMAGE_FORMAT

		static IID_16 := '{0EB34DC9-9F91-41E1-8639-95CD5943906B}'
		/** @returns {Promise<WebView2.PRINT_STATUS>} */
		PrintAsync(printSettings) => (ComCall(113, this, 'ptr', printSettings, 'ptr', WebView2.AsyncHandler(&p, Integer)), p)
		ShowPrintUI(printDialogKind) => ComCall(114, this, 'int', printDialogKind)
		/** @returns {Promise<WebView2.Stream>} */
		PrintToPdfStreamAsync(printSettings) => (ComCall(115, this, 'ptr', printSettings, 'ptr', WebView2.AsyncHandler(&p, WebView2.Stream)), p)

		static IID_17 := '{702E75D4-FD44-434D-9D70-1A68A6B1192A}'
		PostSharedBufferToScript(sharedBuffer, access, additionalDataAsJson) => ComCall(116, this, 'ptr', sharedBuffer, 'int', access, 'wstr', additionalDataAsJson)

		static IID_18 := '{7A626017-28BE-49B2-B865-3BA2B3522D90}'
		/** @param {(sender: WebView2.Core, args: WebView2.LaunchingExternalUriSchemeEventArgs) => void} eventHandler */
		add_LaunchingExternalUriScheme(eventHandler) => (ComCall(117, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2LaunchingExternalUriSchemeEventHandler
		remove_LaunchingExternalUriScheme(token) => ComCall(118, this, 'int64', token)

		static IID_19 := '{6921F954-79B0-437F-A997-C85811897C68}'
		MemoryUsageTargetLevel {
			get => (ComCall(119, this, 'int*', &level := 0), level)
			set => ComCall(120, this, 'int', Value)
		}

		static IID_20 := '{b4bc1926-7305-11ee-b962-0242ac120002}'
		FrameId => (ComCall(121, this, 'uint*', &id := 0), id)

		static IID_21 := '{c4980dea-587b-43b9-8143-3ef3bf552d95}'
		/** @returns {Promise<WebView2.ExecuteScriptResult>} */
		ExecuteScriptWithResultAsync(javaScript) => (ComCall(122, this, 'wstr', javaScript, 'ptr', WebView2.AsyncHandler(&p, WebView2.ExecuteScriptResult)), p)

		static IID_22 := '{DB75DFC7-A857-4632-A398-6969DDE26C0A}'
		AddWebResourceRequestedFilterWithRequestSourceKinds(uri, resourceContext, requestSourceKinds) => ComCall(123, this, 'wstr', uri, 'int', resourceContext, 'int', requestSourceKinds)
		RemoveWebResourceRequestedFilterWithRequestSourceKinds(uri, resourceContext, requestSourceKinds) => ComCall(124, this, 'wstr', uri, 'int', resourceContext, 'int', requestSourceKinds)

		static IID_23 := '{508f0db5-90c4-5872-90a7-267a91377502}'
		/**
		 * Same as PostWebMessageAsJson, but also has support for posting DOM objects to page content.
		 * @param {String} webMessageAsJson
		 * @param {WebView2.ObjectCollectionView} additionalObjects
		 */
		PostWebMessageAsJsonWithAdditionalObjects(webMessageAsJson, additionalObjects) => ComCall(125, this, 'wstr', webMessageAsJson, 'ptr', additionalObjects)

		static IID_24 := '{39a7ad55-4287-5cc1-88a1-c6f458593824}'
		/** @param {(sender: WebView2.Core, args: WebView2.NotificationReceivedEventArgs) => void} eventHandler */
		add_NotificationReceived(eventHandler) => (ComCall(126, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2LaunchingExternalUriSchemeEventHandler
		remove_NotificationReceived(token) => ComCall(127, this, 'int64', token)

		static IID_25 := '{b5a86092-df50-5b4f-a17b-6c8f8b40b771}'
		/** @param {(sender: WebView2.Core, args: WebView2.SaveAsUIShowingEventArgs) => void} eventHandler */
		add_SaveAsUIShowing(eventHandler) => (ComCall(128, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2LaunchingExternalUriSchemeEventHandler
		remove_SaveAsUIShowing(token) => ComCall(129, this, 'int64', token)
		/** @returns {Promise<WebView2.SAVE_AS_UI_RESULT>} */
		ShowSaveAsUIAsync() => (ComCall(130, this, 'ptr', WebView2.AsyncHandler(&p, Integer)), p)

		static IID_26 := '{806268b8-f897-5685-88e5-c45fca0b1a48}'
		/** @param {(sender: WebView2.Core, args: WebView2.SaveFileSecurityCheckStartingEventArgs) => void} eventHandler */
		add_SaveFileSecurityCheckStarting(eventHandler) => (ComCall(131, this, 'ptr', eventHandler, 'int64*', &token := 0), token)
		remove_SaveFileSecurityCheckStarting(token) => ComCall(132, this, 'int64', token)

		static IID_27 := '{00fbe33b-8c07-517c-aa23-0ddd4b5f6fa0}'
		/** @param {(sender: WebView2.Core, args: WebView2.ScreenCaptureStartingEventArgs) => void} eventHandler */
		add_ScreenCaptureStarting(eventHandler) => (ComCall(133, this, 'ptr', eventHandler, 'int64*', &token := 0), token)
		remove_ScreenCaptureStarting(token) => ComCall(134, this, 'int64', token)
	}
	class ClientCertificate extends WebView2.Base {
		static IID := '{e7188076-bcc3-11eb-8529-0242ac130003}'
		Subject => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Issuer => (ComCall(4, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		ValidFrom => (ComCall(5, this, 'double*', &value := 0), value)
		ValidTo => (ComCall(6, this, 'double*', &value := 0), value)
		DerEncodedSerialNumber => (ComCall(7, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		DisplayName => (ComCall(8, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		ToPemEncoding() => (ComCall(9, this, 'ptr*', &pemEncodedData := 0), CoTaskMem_String(pemEncodedData))
		PemEncodedIssuerCertificateChain => (ComCall(10, this, 'ptr*', value := WebView2.StringCollection()), value)
		Kind => (ComCall(11, this, 'int*', &value := 0), value)	; COREWEBVIEW2_CLIENT_CERTIFICATE_KIND
	}
	class CustomSchemeRegistration extends Buffer {
		static IID := '{d60ac92c-37a6-4b26-a39e-95cfe59047bb}'
		/**
		 * Represents the registration of a custom scheme with the CoreWebView2Environment.
		 * https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/icorewebview2customschemeregistration
		 * @param {String} SchemeName The name of the custom scheme to register.
		 * @param {Array} AllowedOrigins The array of origins that are allowed to use the scheme.
		 * @param TreatAsSecure Whether the sites with this scheme will be treated as a Secure Context like an HTTPS site.
		 * @param HasAuthorityComponent Set this property to true if the URIs with this custom scheme will have an authority component (a host for custom schemes).
		 */
		__New(SchemeName, AllowedOrigins, TreatAsSecure := false, HasAuthorityComponent := false) {
			super.__New(11 * A_PtrSize)
			p_this := ObjPtr(this), p_unk := this.Ptr + A_PtrSize
			p := NumPut('ptr', p_unk, this), fnptrs := []
			this.DefineProp('__Delete', { call: __Delete })
			for cb in [
				QueryInterface, AddRef, Release,
				get_SchemeName, get_TreatAsSecure, put_xxx,
				GetAllowedOrigins, SetAllowedOrigins,
				get_HasAuthorityComponent, put_xxx
			]
				p := NumPut('ptr', _ := CallbackCreate(cb), p), fnptrs.Push(_)
			QueryInterface(this, riid, ppvObject) {
				DllCall("ole32.dll\StringFromGUID2", "ptr", riid, "ptr", buf := Buffer(78), "int", 39)
				iid := StrGet(buf)
				if iid = '{d60ac92c-37a6-4b26-a39e-95cfe59047bb}' {
					ObjAddRef(p_this), NumPut('ptr', p_unk, ppvObject)
					return 0
				}
				NumPut('ptr', 0, ppvObject)
				return 0x80004002
			}
			AddRef(this) => ObjAddRef(p_this)
			Release(this) => ObjRelease(p_this)
			put_xxx(this, value) => 0
			get_SchemeName(this, pvalue) {
				p := DllCall('ole32\CoTaskMemAlloc', 'uptr', s := StrLen(SchemeName) * 2 + 2, 'ptr')
				DllCall('RtlMoveMemory', 'ptr', p, 'ptr', StrPtr(SchemeName), 'uptr', s)
				return (NumPut('ptr', p, pvalue), 0)
			}
			get_TreatAsSecure(this, pvalue) => (NumPut('int', TreatAsSecure, pvalue), 0)
			get_HasAuthorityComponent(this, pvalue) => (NumPut('int', HasAuthorityComponent, pvalue), 0)
			GetAllowedOrigins(this, pallowedOriginsCount, pallowedOrigins) {
				local l, p, p, ps
				NumPut('uint', l := AllowedOrigins.Length, pallowedOriginsCount)
				if l {
					p := p := DllCall('ole32\CoTaskMemAlloc', 'uptr', l * A_PtrSize, 'ptr')
					for origin in AllowedOrigins {
						ps := DllCall('ole32\CoTaskMemAlloc', 'uptr', s := StrLen(origin) * 2 + 2, 'ptr')
						DllCall('RtlMoveMemory', 'ptr', ps, 'ptr', StrPtr(origin), 'uptr', s)
						p := NumPut('ptr', ps, p)
					}
				} else p := 0
				NumPut('ptr', p, pallowedOrigins)
				return 0
			}
			SetAllowedOrigins(this, allowedOriginsCount, pallowedOrigins) {
				AllowedOrigins := []
				loop allowedOriginsCount
					AllowedOrigins.Push(StrGet(NumGet(pallowedOrigins, (A_Index - 1) * A_PtrSize, 'ptr')))
				return 0
			}
			__Delete(*) {
				for ptr in fnptrs
					CallbackFree(ptr)
			}
		}
	}
	class ClientCertificateCollection extends WebView2.List {
		static IID := '{ef5674d2-bcc3-11eb-8529-0242ac130003}'
		Count => (ComCall(3, this, 'uint*', &value := 0), value)
		GetValueAtIndex(index) => (ComCall(4, this, 'uint', index, 'ptr*', certificate := WebView2.ClientCertificate()), certificate)
	}
	class ClientCertificateRequestedEventArgs extends WebView2.Base {
		static IID := '{bc59db28-bcc3-11eb-8529-0242ac130003}'
		Host => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Port => (ComCall(4, this, 'int*', &value := 0), value)
		IsProxy => (ComCall(5, this, 'int*', &value := 0), value)
		AllowedCertificateAuthorities => (ComCall(6, this, 'ptr*', value := WebView2.StringCollection()), value)
		MutuallyTrustedCertificates => (ComCall(7, this, 'ptr*', value := WebView2.ClientCertificateCollection()), value)
		SelectedCertificate {
			get => (ComCall(8, this, 'ptr*', value := WebView2.ClientCertificate()), value)
			set => ComCall(9, this, 'ptr', Value)
		}
		Cancel {
			get => (ComCall(10, this, 'int*', &value := 0), value)
			set => ComCall(11, this, 'int', Value)
		}
		Handled {
			get => (ComCall(12, this, 'int*', &value := 0), value)
			set => ComCall(13, this, 'int', Value)
		}
		GetDeferral() => (ComCall(14, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
	}
	class DOMContentLoadedEventArgs extends WebView2.Base {
		static IID := '{16B1E21A-C503-44F2-84C9-70ABA5031283}'
		NavigationId => (ComCall(3, this, 'int64*', &navigationId := 0), navigationId)
	}
	class Deferral extends WebView2.Base {
		static IID := '{c10e7f7b-b585-46f0-a623-8befbf3e4ee0}'
		Complete() => ComCall(3, this)
	}
	class DevToolsProtocolEventReceivedEventArgs extends WebView2.Base {
		static IID := '{653c2959-bb3a-4377-8632-b58ada4e66c4}'
		ParameterObjectAsJson => (ComCall(3, this, 'ptr*', &parameterObjectAsJson := 0), CoTaskMem_String(parameterObjectAsJson))

		static IID_2 := '{2DC4959D-1494-4393-95BA-BEA4CB9EBD1B}'
		SessionId => (ComCall(4, this, 'ptr*', &sessionId := 0), CoTaskMem_String(sessionId))
	}
	class DevToolsProtocolEventReceiver extends WebView2.Base {
		static IID := '{b32ca51a-8371-45e9-9317-af021d080367}'
		/** @param {(sender: WebView2.DevToolsProtocolEventReceiver, args: WebView2.DevToolsProtocolEventReceivedEventArgs) => void} eventHandler */
		add_DevToolsProtocolEventReceived(eventHandler) => (ComCall(3, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2DevToolsProtocolEventReceivedEventHandler
		remove_DevToolsProtocolEventReceived(token) => ComCall(4, this, 'int64', token)
	}
	class DownloadOperation extends WebView2.Base {
		static IID := '{3d6b6cf2-afe1-44c7-a995-c65117714336}'
		/** @param {(sender: WebView2.DownloadOperation, args: IUnknown) => void} eventHandler */
		add_BytesReceivedChanged(eventHandler) => (ComCall(3, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2BytesReceivedChangedEventHandler
		remove_BytesReceivedChanged(token) => ComCall(4, this, 'int64', token)
		/** @param {(sender: WebView2.DownloadOperation, args: IUnknown) => void} eventHandler */
		add_EstimatedEndTimeChanged(eventHandler) => (ComCall(5, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2EstimatedEndTimeChangedEventHandler
		remove_EstimatedEndTimeChanged(token) => ComCall(6, this, 'int64', token)
		/** @param {(sender: WebView2.DownloadOperation, args: IUnknown) => void} eventHandler */
		add_StateChanged(eventHandler) => (ComCall(7, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2StateChangedEventHandler
		remove_StateChanged(token) => ComCall(8, this, 'int64', token)
		Uri => (ComCall(9, this, 'ptr*', &uri := 0), CoTaskMem_String(uri))
		ContentDisposition => (ComCall(10, this, 'ptr*', &contentDisposition := 0), CoTaskMem_String(contentDisposition))
		MimeType => (ComCall(11, this, 'ptr*', &mimeType := 0), CoTaskMem_String(mimeType))
		TotalBytesToReceive => (ComCall(12, this, 'int64*', &totalBytesToReceive := 0), totalBytesToReceive)
		BytesReceived => (ComCall(13, this, 'int64*', &bytesReceived := 0), bytesReceived)
		EstimatedEndTime => (ComCall(14, this, 'ptr*', &estimatedEndTime := 0), CoTaskMem_String(estimatedEndTime))
		ResultFilePath => (ComCall(15, this, 'ptr*', &resultFilePath := 0), CoTaskMem_String(resultFilePath))
		State => (ComCall(16, this, 'int*', &downloadState := 0), downloadState)	; COREWEBVIEW2_DOWNLOAD_STATE
		InterruptReason => (ComCall(17, this, 'int*', &interruptReason := 0), interruptReason)	; COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON
		Cancel() => ComCall(18, this)
		Pause() => ComCall(19, this)
		Resume() => ComCall(20, this)
		CanResume => (ComCall(21, this, 'int*', &canResume := 0), canResume)
	}
	class DownloadStartingEventArgs extends WebView2.Base {
		static IID := '{e99bbe21-43e9-4544-a732-282764eafa60}'
		DownloadOperation => (ComCall(3, this, 'ptr*', downloadOperation := WebView2.DownloadOperation()), downloadOperation)
		Cancel {
			get => (ComCall(4, this, 'int*', &cancel := 0), cancel)
			set => ComCall(5, this, 'int', Value)
		}
		ResultFilePath {
			get => (ComCall(6, this, 'ptr*', &resultFilePath := 0), CoTaskMem_String(resultFilePath))
			set => ComCall(7, this, 'wstr', Value)
		}
		Handled {
			get => (ComCall(8, this, 'int*', &handled := 0), handled)
			set => ComCall(9, this, 'int', Value)
		}
		GetDeferral() => (ComCall(10, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
	}
	class Environment extends WebView2.Base {
		static IID := '{b96d755e-0319-4e92-a296-23436f46a1fc}'
		/** @returns {Promise<WebView2.Controller>} */
		CreateCoreWebView2ControllerAsync(parentWindow) => (ComCall(3, this, 'ptr', parentWindow, 'ptr', WebView2.AsyncHandler(&p, WebView2.Controller)), p.then(r => r.Fill()))
		CreateWebResourceResponse(content, statusCode, reasonPhrase, headers) => (ComCall(4, this, 'ptr', content, 'int', statusCode, 'wstr', reasonPhrase, 'wstr', headers, 'ptr*', response := WebView2.WebResourceResponse()), response)
		BrowserVersionString => (ComCall(5, this, 'ptr*', &versionInfo := 0), CoTaskMem_String(versionInfo))
		/** @param {(sender: WebView2.Environment, args: IUnknown) => void} eventHandler */
		add_NewBrowserVersionAvailable(eventHandler) => (ComCall(6, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2NewBrowserVersionAvailableEventHandler
		remove_NewBrowserVersionAvailable(token) => ComCall(7, this, 'int64', token)

		static IID_2 := '{41F3632B-5EF4-404F-AD82-2D606C5A9A21}'
		CreateWebResourceRequest(uri, method, postData, headers) => (ComCall(8, this, 'wstr', uri, 'wstr', method, 'ptr', postData, 'wstr', headers, 'ptr*', request := WebView2.WebResourceRequest()), request)

		static IID_3 := '{80a22ae3-be7c-4ce2-afe1-5a50056cdeeb}'
		/** @returns {Promise<WebView2.CompositionController>} */
		CreateCoreWebView2CompositionControllerAsync(parentWindow) => (ComCall(9, this, 'ptr', parentWindow, 'ptr', WebView2.AsyncHandler(&p, WebView2.CompositionController)), p)
		CreateCoreWebView2PointerInfo() => (ComCall(10, this, 'ptr*', pointerInfo := WebView2.PointerInfo()), pointerInfo)

		static IID_4 := '{20944379-6dcf-41d6-a0a0-abc0fc50de0d}'
		GetAutomationProviderForWindow(hwnd) => (ComCall(11, this, 'ptr', hwnd, 'ptr*', &provider := 0), ComValue(0xd, provider))

		static IID_5 := '{319e423d-e0d7-4b8d-9254-ae9475de9b17}'
		/** @param {(sender: WebView2.Environment, args: WebView2.BrowserProcessExitedEventArgs) => void} eventHandler */
		add_BrowserProcessExited(eventHandler) => (ComCall(12, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2BrowserProcessExitedEventHandler
		remove_BrowserProcessExited(token) => ComCall(13, this, 'int64', token)

		static IID_6 := '{e59ee362-acbd-4857-9a8e-d3644d9459a9}'
		CreatePrintSettings() => (ComCall(14, this, 'ptr*', printSettings := WebView2.PrintSettings()), printSettings)

		static IID_7 := '{43C22296-3BBD-43A4-9C00-5C0DF6DD29A2}'
		UserDataFolder => (ComCall(15, this, 'ptr*', &value := 0), CoTaskMem_String(value))

		static IID_8 := '{D6EB91DD-C3D2-45E5-BD29-6DC2BC4DE9CF}'
		/** @param {(sender: WebView2.Environment, args: IUnknown) => void} eventHandler */
		add_ProcessInfosChanged(eventHandler) => (ComCall(16, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2ProcessInfosChangedEventHandler
		remove_ProcessInfosChanged(token) => ComCall(17, this, 'int64', token)
		GetProcessInfos() => (ComCall(18, this, 'ptr*', value := WebView2.ProcessInfoCollection()), value)

		static IID_9 := '{f06f41bf-4b5a-49d8-b9f6-fa16cd29f274}'
		CreateContextMenuItem(label, iconStream, kind) => (ComCall(19, this, 'wstr', label, 'ptr', iconStream, 'int', kind, 'ptr*', item := WebView2.ContextMenuItem()), item)	; IStream*, COREWEBVIEW2_CONTEXT_MENU_ITEM_KIND

		static IID_10 := '{ee0eb9df-6f12-46ce-b53f-3f47b9c928e0}'
		CreateCoreWebView2ControllerOptions() => (ComCall(20, this, 'ptr*', options := WebView2.ControllerOptions()), options)
		/** @returns {Promise<WebView2.Controller>} */
		CreateCoreWebView2ControllerWithOptionsAsync(parentWindow, options) => (ComCall(21, this, 'ptr', parentWindow, 'ptr', options, 'ptr', WebView2.AsyncHandler(&p, WebView2.Controller)), p.then(r => r.Fill()))	; ICoreWebView2ControllerOptions
		/** @returns {Promise<WebView2.CompositionController>} */
		CreateCoreWebView2CompositionControllerWithOptionsAsync(parentWindow, options) => (ComCall(22, this, 'ptr', parentWindow, 'ptr', options, 'ptr', WebView2.AsyncHandler(&p, WebView2.CompositionController)), p)	; ICoreWebView2ControllerOptions

		static IID_11 := '{F0913DC6-A0EC-42EF-9805-91DFF3A2966A}'
		FailureReportFolderPath => (ComCall(23, this, 'ptr*', &value := 0), CoTaskMem_String(value))

		static IID_12 := '{F503DB9B-739F-48DD-B151-FDFCF253F54E}'
		CreateSharedBuffer(size) => (ComCall(24, this, 'uint64', size, 'ptr*', shared_buffer := WebView2.SharedBuffer()), shared_buffer)

		static IID_13 := '{af641f58-72b2-11ee-b962-0242ac120002}'
		/** @returns {Promise<WebView2.ProcessExtendedInfoCollection>} */
		GetProcessExtendedInfosAsync() => (ComCall(25, this, 'ptr', WebView2.AsyncHandler(&p, WebView2.ProcessExtendedInfoCollection)), p)

		static IID_14 := 'a5e9fad9-c875-59da-9bd7-473aa5ca1cef'
		/**
		 * @param {$FilePath} path 
		 * @param {WebView2.FILE_SYSTEM_HANDLE_PERMISSION} permission
		 */
		CreateWebFileSystemFileHandle(path, permission) => ComCall(26, this, 'wstr', path, 'int', permission, 'ptr*', value := WebView2.FileSystemHandle(), value)
		/**
		 * @param {$DirPath} path 
		 * @param {WebView2.FILE_SYSTEM_HANDLE_PERMISSION} permission
		 */
		CreateWebFileSystemDirectoryHandle(path, permission) => ComCall(27, this, 'wstr', path, 'int', permission, 'ptr*', value := WebView2.FileSystemHandle(), value)
		/** @param {Array<IUnknown>} objects */
		CreateObjectCollection(objects) {
			items := Buffer(A_PtrSize * len := objects.Length), p := items.Ptr
			for it in objects
				p := NumPut('ptr', it.Ptr, p)
			ComCall(28, this, 'uint', len, 'ptr', items, 'ptr*', objectCollection := WebView2.ObjectCollection())
			return objectCollection
		}
	}
	class EnvironmentOptions extends Buffer {
		/**
		 * @param {Object} opts Options used to create WebView2 Environment.
		 * @param {String} opts.AdditionalBrowserArguments Changes the behavior of the WebView.
		 * @param {Bool} opts.AllowSingleSignOnUsingOSPrimaryAccount The AllowSingleSignOnUsingOSPrimaryAccount property is used to enable single sign on with Azure Active Directory (AAD) and personal Microsoft Account (MSA) resources inside WebView.
		 * @param {String} opts.Language The default display language for WebView.
		 * @param {String} opts.TargetCompatibleBrowserVersion Specifies the version of the WebView2 Runtime binaries required to be compatible with your app.
		 * @param {Bool} opts.ExclusiveUserDataFolderAccess Whether other processes can create WebView2 from WebView2Environment created with the same user data folder and therefore sharing the same WebView browser process instance.
		 * @param {Bool} opts.IsCustomCrashReportingEnabled When IsCustomCrashReportingEnabled is set to TRUE, Windows won't send crash data to Microsoft endpoint.
		 * @param {Array} opts.CustomSchemeRegistrations Array of custom scheme registrations.
		 * @param {Bool} opts.EnableTrackingPrevention The EnableTrackingPrevention property is used to enable/disable tracking prevention feature in WebView2.
		 * @param {Bool} opts.AreBrowserExtensionsEnabled When AreBrowserExtensionsEnabled is set to true, new extensions can be added to user profile and used.
		 * @param {WebView2.CHANNEL_SEARCH_KIND} opts.ChannelSearchKind The ChannelSearchKind property is CoreWebView2ChannelSearchKind.MostStable by default and environment creation searches for a release channel on the machine from most to least stable using the first channel found. The default search order is: WebView2 Release -> Beta -> Dev -> Canary.
		 * @param {WebView2.RELEASE_CHANNELS} opts.ReleaseChannels OR operation(s) can be applied to multiple to create a mask. The default value is a mask of all the channels. By default, environment creation searches for channels from most to least stable, using the first channel found on the device.
		 * @param {WebView2.SCROLLBAR_STYLE} opts.ScrollBarStyle The ScrollBar style being set on the WebView2 Environment.
		 */
		__New(opts) {
			cbs := [
				; options
				QueryInterface, AddRef, Release,
				get_xxx_str.Bind('AdditionalBrowserArguments'), put_xxx,
				get_xxx_str.Bind('Language'), put_xxx,
				get_xxx_str.Bind('TargetCompatibleBrowserVersion'), put_xxx,
				get_xxx_int.Bind('AllowSingleSignOnUsingOSPrimaryAccount'), put_xxx,
				; options2
				QueryInterface, AddRef, Release,
				get_xxx_int.Bind('ExclusiveUserDataFolderAccess'), put_xxx,
				; options3
				QueryInterface, AddRef, Release,
				get_xxx_int.Bind('IsCustomCrashReportingEnabled'), put_xxx,
				; options4
				QueryInterface, AddRef, Release,
				GetCustomSchemeRegistrations, SetCustomSchemeRegistrations,
				; options5
				QueryInterface, AddRef, Release,
				get_xxx_int.Bind('EnableTrackingPrevention'), put_xxx,
				; options6
				QueryInterface, AddRef, Release,
				get_xxx_int.Bind('AreBrowserExtensionsEnabled'), put_xxx,
				; options7
				QueryInterface, AddRef, Release,
				get_xxx_int.Bind('ChannelSearchKind'), put_xxx,
				get_xxx_int.Bind('ReleaseChannels'), put_xxx,
				; options8
				QueryInterface, AddRef, Release,
				get_xxx_int.Bind('ScrollBarStyle'), put_xxx,
			]
			n := 8, i := 0
			super.__New((n + cbs.Length) * A_PtrSize)
			p_this := ObjPtr(this), p_unk := this.Ptr, p := p_unk + n * A_PtrSize
			mp := Map(), fnptrs := [], this.DefineProp('__Delete', { call: __Delete })
			for cb in cbs {
				if cb == QueryInterface
					NumPut('ptr', p, this, (i++) * A_PtrSize)
				p := NumPut('ptr', mp.Get(cb, 0) || mp[cb] := CallbackCreate(cb, , cb.MinParams || 2), p)
			}
			for _, p in mp
				fnptrs.Push(p)
			QueryInterface(this, riid, ppvObject) {
				static iids := Map(
					'{2FDE08A8-1E9A-4766-8C05-95A9CEB9D1C5}', 0,	; ICoreWebView2EnvironmentOptions
					'{FF85C98A-1BA7-4A6B-90C8-2B752C89E9E2}', 1,	; ICoreWebView2EnvironmentOptions2
					'{4A5C436E-A9E3-4A2E-89C3-910D3513F5CC}', 2,	; ICoreWebView2EnvironmentOptions3
					'{AC52D13F-0D38-475A-9DCA-876580D6793E}', 3,	; ICoreWebView2EnvironmentOptions4
					'{0AE35D64-C47F-4464-814E-259C345D1501}', 4,	; ICoreWebView2EnvironmentOptions5
					'{57D29CC3-C84F-42A0-B0E2-EFFBD5E179DE}', 5,	; ICoreWebView2EnvironmentOptions6
					'{C48D539F-E39F-441C-AE68-1F66E570BDC5}', 6,	; ICoreWebView2EnvironmentOptions7
					'{7c7ecf51-e918-5caf-853c-e9a2bcc27775}', 7,	; ICoreWebView2EnvironmentOptions8
				)
				DllCall("ole32.dll\StringFromGUID2", "ptr", riid, "ptr", buf := Buffer(78), "int", 39)
				if (index := iids.Get(iid := StrUpper(StrGet(buf)), -1)) >= 0 {
					ObjAddRef(p_this)
					NumPut('ptr', p_unk + index * A_PtrSize, ppvObject)
					return 0
				}
				NumPut('ptr', 0, ppvObject)
				return 0x80004002
			}
			AddRef(this) => ObjAddRef(p_this)
			Release(this) => ObjRelease(p_this)
			put_xxx(this, value) => 0
			get_xxx_str(prop, this, pvalue) {
				if opts.HasOwnProp(prop) {
					p := DllCall('ole32\CoTaskMemAlloc', 'uptr', s := StrLen(v := opts.%prop%) * 2 + 2, 'ptr')
					DllCall('RtlMoveMemory', 'ptr', p, 'ptr', StrPtr(v), 'uptr', s)
				} else p := 0
				return (NumPut('ptr', p, pvalue), 0)
			}
			get_xxx_int(prop, this, pvalue) {
				if opts.HasOwnProp(prop)
					v := opts.%prop%
				else switch prop {
					case 'EnableTrackingPrevention': v := true
					case 'ReleaseChannels': v := 15
					default: v := 0
				}
				return (NumPut('int', v, pvalue), 0)
			}
			GetCustomSchemeRegistrations(this, pcount, pschemeRegistrations) {
				if opts.HasOwnProp('CustomSchemeRegistrations') && (csrs := opts.CustomSchemeRegistrations).Length {
					NumPut('uint', csrs.Length, pcount)
					NumPut('ptr', p := DllCall('ole32\CoTaskMemAlloc', 'uptr', csrs.Length * A_PtrSize, 'ptr'), pschemeRegistrations)
					for csr in csrs
						ObjPtrAddRef(csr), p := NumPut('ptr', csr.Ptr, p)
				} else NumPut('uint', 0, pcount), NumPut('ptr', 0, pschemeRegistrations)
				return 0
			}
			SetCustomSchemeRegistrations(this, count, schemeRegistrations) => 0
			__Delete(*) {
				for ptr in fnptrs
					CallbackFree(ptr)
			}
		}
	}
	class ExecuteScriptResult extends WebView2.Base {
		static IID := '{0CE15963-3698-4DF7-9399-71ED6CDD8C9F}'
		Succeeded => (ComCall(3, this, 'int*', &value := 0), value)
		ResultAsJson => (ComCall(4, this, 'ptr*', &jsonResult := 0), CoTaskMem_String(jsonResult))
		TryGetResultAsString(&resultIsString?) => (ComCall(5, this, 'ptr*', &result := 0, 'int*', &resultIsString := 0), CoTaskMem_String(result))
		Exception => (ComCall(6, this, 'ptr*', exception := WebView2.ScriptException()), exception)
	}
	class File extends WebView2.Base {
		static IID := '{f2c19559-6bc1-4583-a757-90021be9afec}'
		Path => (ComCall(3, this, 'ptr*', &path := 0), CoTaskMem_String(path))
	}
	class FileSystemHandle extends WebView2.Base {
		static IID := '{c65100ac-0de2-5551-a362-23d9bd1d0e1f}'
		/** @type {WebView2.FILE_SYSTEM_HANDLE_KIND} */
		Kind => (ComCall(3, this, 'int*', &value := 0), value)
		Path => (ComCall(4, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		/** @type {WebView2.FILE_SYSTEM_HANDLE_PERMISSION} */
		Permission => (ComCall(5, this, 'int*', &value := 0), value)
	}
	class Frame extends WebView2.Base {
		static IID := '{f1131a5e-9ba9-11eb-a8b3-0242ac130003}'
		Name => (ComCall(3, this, 'ptr*', &name := 0), CoTaskMem_String(name))
		/** @param {(sender: WebView2.Frame, args: IUnknown) => void} eventHandler */
		add_NameChanged(eventHandler) => (ComCall(4, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FrameNameChangedEventHandler
		remove_NameChanged(token) => ComCall(5, this, 'int64', token)
		AddHostObjectToScriptWithOrigins(name, object, originsArr*) {
			if originsCount := originsArr.Length {
				p := (origins := Buffer(originsCount * A_PtrSize)).Ptr
				loop originsCount
					p := NumPut('ptr', StrPtr(originsArr[A_Index]), p)
			}
			ComCall(6, this, 'wstr', name, 'ptr', ComVar(object), 'uint', originsCount, 'ptr', origins)	; LPCWSTR*
		}
		RemoveHostObjectFromScript(name) => ComCall(7, this, 'wstr', name)
		/** @param {(sender: WebView2.Frame, args: IUnknown) => void} eventHandler */
		add_Destroyed(eventHandler) => (ComCall(8, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FrameDestroyedEventHandler
		remove_Destroyed(token) => ComCall(9, this, 'int64', token)
		IsDestroyed() => (ComCall(10, this, 'int*', &destroyed := 0), destroyed)

		static IID_2 := '{7a6a5834-d185-4dbf-b63f-4a9bc43107d4}'
		/** @param {(sender: WebView2.Frame, args: WebView2.NavigationStartingEventArgs) => void} eventHandler */
		add_NavigationStarting(eventHandler) => (ComCall(11, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FrameNavigationStartingEventHandler
		remove_NavigationStarting(token) => ComCall(12, this, 'int64', token)
		/** @param {(sender: WebView2.Frame, args: WebView2.ContentLoadingEventArgs) => void} eventHandler */
		add_ContentLoading(eventHandler) => (ComCall(13, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FrameContentLoadingEventHandler
		remove_ContentLoading(token) => ComCall(14, this, 'int64', token)
		/** @param {(sender: WebView2.Frame, args: WebView2.NavigationCompletedEventArgs) => void} eventHandler */
		add_NavigationCompleted(eventHandler) => (ComCall(15, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FrameNavigationCompletedEventHandler
		remove_NavigationCompleted(token) => ComCall(16, this, 'int64', token)
		/** @param {(sender: WebView2.Frame, args: WebView2.DOMContentLoadedEventArgs) => void} eventHandler */
		add_DOMContentLoaded(eventHandler) => (ComCall(17, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FrameDOMContentLoadedEventHandler
		remove_DOMContentLoaded(token) => ComCall(18, this, 'int64', token)
		/** @returns {Promise<String>} */
		ExecuteScriptAsync(javaScript) => (ComCall(19, this, 'wstr', javaScript, 'ptr', WebView2.AsyncHandler(&p, StrGet)), p)
		PostWebMessageAsJson(webMessageAsJson) => ComCall(20, this, 'wstr', webMessageAsJson)
		PostWebMessageAsString(webMessageAsString) => ComCall(21, this, 'wstr', webMessageAsString)
		/** @param {(sender: WebView2.Frame, args: WebView2.WebMessageReceivedEventArgs) => void} eventHandler */
		add_WebMessageReceived(eventHandler) => (ComCall(22, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FrameWebMessageReceivedEventHandler
		remove_WebMessageReceived(token) => ComCall(23, this, 'int64', token)

		static IID_3 := '{b50d82cc-cc28-481d-9614-cb048895e6a0}'
		/** @param {(sender: WebView2.Frame, args: WebView2.PermissionRequestedEventArgs) => void} eventHandler */
		add_PermissionRequested(eventHandler) => (ComCall(24, this, 'ptr', eventHandler, 'int64*', &token := 0), token)	; ICoreWebView2FramePermissionRequestedEventHandler
		remove_PermissionRequested(token) => ComCall(25, this, 'int64', token)

		static IID_4 := '{188782DC-92AA-4732-AB3C-FCC59F6F68B9}'
		PostSharedBufferToScript(sharedBuffer, access, additionalDataAsJson) => ComCall(26, this, 'ptr', sharedBuffer, 'int', access, 'wstr', additionalDataAsJson)

		static IID_5 := '{99d199c4-7305-11ee-b962-0242ac120002}'
		FrameId => (ComCall(27, this, 'uint*', &id := 0), id)

		static IID_6 := '{0de611fd-31e9-5ddc-9d71-95eda26eff32}'
		/** @param {(sender: WebView2.Frame, args: WebView2.ScreenCaptureStartingEventArgs) => void} eventHandler */
		add_ScreenCaptureStarting(eventHandler) => (ComCall(28, this, 'ptr', eventHandler, 'int64*', &token := 0), token)
		remove_ScreenCaptureStarting(token) => ComCall(29, this, 'int64', token)
	}
	class FrameCreatedEventArgs extends WebView2.Base {
		static IID := '{4d6e7b5e-9baa-11eb-a8b3-0242ac130003}'
		Frame => (ComCall(3, this, 'ptr*', frame := WebView2.Frame()), frame)
	}
	class FrameInfo extends WebView2.Base {
		static IID := '{da86b8a1-bdf3-4f11-9955-528cefa59727}'
		Name => (ComCall(3, this, 'ptr*', &name := 0), CoTaskMem_String(name))
		Source => (ComCall(4, this, 'ptr*', &source := 0), CoTaskMem_String(source))

		static IID_2 := this.DefaultIID := '{56f85cfa-72c4-11ee-b962-0242ac120002}'
		ParentFrameInfo => (ComCall(5, this, 'ptr*', frameInfo := WebView2.FrameInfo()), frameInfo)
		FrameId => (ComCall(6, this, 'uint*', &id := 0), id)
		FrameKind => (ComCall(7, this, 'uint*', &kind := 0), kind)
	}
	class FrameInfoCollection extends WebView2.Base {
		static IID := '{8f834154-d38e-4d90-affb-6800a7272839}'
		GetIterator() => (ComCall(3, this, 'ptr*', iterator := WebView2.FrameInfoCollectionIterator()), iterator)
	}
	class FrameInfoCollectionIterator extends WebView2.Base {
		static IID := '{1bf89e2d-1b2b-4629-b28f-05099b41bb03}'
		HasCurrent => (ComCall(3, this, 'int*', &hasCurrent := 0), hasCurrent)
		GetCurrent() => (ComCall(4, this, 'ptr*', frameInfo := WebView2.FrameInfo()), frameInfo)
		MoveNext() => (ComCall(5, this, 'int*', &hasNext := 0), hasNext)
		__Enum(n) => (&fi, *) => this.HasCurrent && (fi := this.GetCurrent(), this.MoveNext(), true)
	}
	class Handler extends Buffer {
		/**
		 * Construct ICoreWebView2 Event or Completed Handler.
		 * @param invoke Invoke function of handler.
		 * The first parameter of the callback function is the event interface pointer.
		 * @see https://learn.microsoft.com/en-us/microsoft-edge/webview2/reference/win32/#delegates
		 */
		static Call(invoke, numParams := 3) {
			static pfns := [CallbackCreate(QueryInterface), CallbackCreate(AddRef), CallbackCreate(Release)]
				.DefineProp('__Delete', { call: __Delete })
			if HasMethod(invoke) {
				handler := super(6 * A_PtrSize)
				NumPut('ptr', handler.Ptr + 2 * A_PtrSize, 'ptr', ObjPtr(handler),
					'ptr', pfns[1], 'ptr', pfns[2], 'ptr', pfns[3],
					'ptr', CallbackCreate(invoke, , numParams), handler)
				handler.__Delete := (this) => CallbackFree(NumGet(this, 5 * A_PtrSize, 'ptr'))
				return handler
			}
			return invoke
			QueryInterface(interface, riid, ppvObject) => 0x80004002
			AddRef(this) => ObjAddRef(NumGet(this, A_PtrSize, 'ptr'))
			Release(this) => ObjRelease(NumGet(this, A_PtrSize, 'ptr'))
			__Delete(this) {
				for p in this
					CallbackFree(p)
			}
		}
	}
	class HttpHeadersCollectionIterator extends WebView2.Base {
		static IID := '{0702fc30-f43b-47bb-ab52-a42cb552ad9f}'
		GetCurrentHeader(&name, &value) {
			ComCall(3, this, 'ptr*', &name := 0, 'ptr*', &value := 0)
			name := CoTaskMem_String(name), value := CoTaskMem_String(value)
		}
		HasCurrentHeader => (ComCall(4, this, 'int*', &hasCurrent := 0), hasCurrent)
		MoveNext() => (ComCall(5, this, 'int*', &hasNext := 0), hasNext)
		__Enum(n) => (&name, &value, *) => this.HasCurrentHeader && (this.GetCurrentHeader(&name, &value), this.MoveNext(), true)
	}
	class HttpRequestHeaders extends WebView2.Base {
		static IID := '{e86cac0e-5523-465c-b536-8fb9fc8c8c60}'
		GetHeader(name) => (ComCall(3, this, 'wstr', name, 'ptr*', &value := 0), CoTaskMem_String(value))
		GetHeaders(name) => (ComCall(4, this, 'wstr', name, 'ptr*', iterator := WebView2.HttpHeadersCollectionIterator()), iterator)
		RetVal(name) => (ComCall(5, this, 'wstr', name, 'int*', &RetVal := 0), RetVal)
		SetHeader(name, value) => ComCall(6, this, 'wstr', name, 'wstr', value)
		RemoveHeader(name) => ComCall(7, this, 'wstr', name)
		GetIterator() => (ComCall(8, this, 'ptr*', iterator := WebView2.HttpHeadersCollectionIterator()), iterator)
	}
	class HttpResponseHeaders extends WebView2.Base {
		static IID := '{03c5ff5a-9b45-4a88-881c-89a9f328619c}'
		AppendHeader(name, value) => ComCall(3, this, 'wstr', name, 'wstr', value)
		RetVal(name) => (ComCall(4, this, 'wstr', name, 'int*', &RetVal := 0), RetVal)
		GetHeader(name) => (ComCall(5, this, 'wstr', name, 'ptr*', &value := 0), CoTaskMem_String(value))
		GetHeaders(name) => (ComCall(6, this, 'wstr', name, 'ptr*', iterator := WebView2.HttpHeadersCollectionIterator()), iterator)
		GetIterator() => (ComCall(7, this, 'ptr*', iterator := WebView2.HttpHeadersCollectionIterator()), iterator)
	}
	class LaunchingExternalUriSchemeEventArgs extends WebView2.Base {
		static IID := '{07D1A6C3-7175-4BA1-9306-E593CA07E46C}'
		Uri => (ComCall(3, this, 'ptr*', value := 0), CoTaskMem_String(value))
		InitiatingOrigin => (ComCall(4, this, 'ptr*', value := 0), CoTaskMem_String(value))
		IsUserInitiated => (ComCall(5, this, 'int*', &value := 0), value)
		Cancel {
			get => (ComCall(6, this, 'int*', &value := 0), value)
			set => ComCall(7, this, 'int', Value)
		}
		GetDeferral() => (ComCall(8, this, 'ptr*', value := WebView2.Deferral()), value)
	}
	class MoveFocusRequestedEventArgs extends WebView2.Base {
		static IID := '{2d6aa13b-3839-4a15-92fc-d88b3c0d9c9d}'
		Reason => (ComCall(3, this, 'int*', &reason := 0), reason)	; COREWEBVIEW2_MOVE_FOCUS_REASON
		Handled {
			get => (ComCall(4, this, 'int*', &value := 0), value)
			set => ComCall(5, this, 'int', Value)
		}
	}
	class NavigationCompletedEventArgs extends WebView2.Base {
		static IID := '{30d68b7d-20d9-4752-a9ca-ec8448fbb5c1}'
		IsSuccess => (ComCall(3, this, 'int*', &isSuccess := 0), isSuccess)
		WebErrorStatus => (ComCall(4, this, 'int*', &webErrorStatus := 0), webErrorStatus)	; COREWEBVIEW2_WEB_ERROR_STATUS
		NavigationId => (ComCall(5, this, 'int64*', &navigationId := 0), navigationId)

		static IID_2 := '{FDF8B738-EE1E-4DB2-A329-8D7D7B74D792}'
		HttpStatusCode => (ComCall(6, this, 'int*', &http_status_code := 0), http_status_code)
	}
	class NavigationStartingEventArgs extends WebView2.Base {
		static IID := '{5b495469-e119-438a-9b18-7604f25f2e49}'
		Uri => (ComCall(3, this, 'ptr*', &uri := 0), CoTaskMem_String(uri))
		IsUserInitiated => (ComCall(4, this, 'int*', &isUserInitiated := 0), isUserInitiated)
		IsRedirected => (ComCall(5, this, 'int*', &isRedirected := 0), isRedirected)
		RequestHeaders => (ComCall(6, this, 'ptr*', requestHeaders := WebView2.HttpRequestHeaders()), requestHeaders)
		Cancel {
			get => (ComCall(7, this, 'int*', &cancel := 0), cancel)
			set => ComCall(8, this, 'int', Value)
		}
		NavigationId => (ComCall(9, this, 'int64*', &navigationId := 0), navigationId)

		static IID_2 := '{9086BE93-91AA-472D-A7E0-579F2BA006AD}'
		AdditionalAllowedFrameAncestors {
			get => (ComCall(10, this, 'ptr*', &value := 0), CoTaskMem_String(value))
			set => ComCall(11, this, 'wstr', Value)
		}

		static IID_3 := '{DDFFE494-4942-4BD2-AB73-35B8FF40E19F}'
		NavigationKind => (ComCall(12, this, 'int*', &navigation_kind := 0), navigation_kind)
	}
	class NewWindowRequestedEventArgs extends WebView2.Base {
		static IID := '{34acb11c-fc37-4418-9132-f9c21d1eafb9}'
		Uri => (ComCall(3, this, 'ptr*', &uri := 0), CoTaskMem_String(uri))
		NewWindow {
			set => ComCall(4, this, 'ptr', Value)
			get => (ComCall(5, this, 'ptr*', newWindow := WebView2.Core()), newWindow)
		}
		Handled {
			set => ComCall(6, this, 'int', Value)
			get => (ComCall(7, this, 'int*', &handled := 0), handled)
		}
		IsUserInitiated => (ComCall(8, this, 'int*', &isUserInitiated := 0), isUserInitiated)
		GetDeferral() => (ComCall(9, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
		WindowFeatures => (ComCall(10, this, 'ptr*', value := WebView2.WindowFeatures()), value)

		static IID_2 := '{bbc7baed-74c6-4c92-b63a-7f5aeae03de3}'
		Name => (ComCall(11, this, 'ptr*', &value := 0), CoTaskMem_String(value))

		static IID_3 := '{842bed3c-6ad6-4dd9-b938-28c96667ad66}'
		OriginalSourceFrameInfo => (ComCall(12, this, 'ptr*', frameInfo := WebView2.FrameInfo()), frameInfo)
	}
	class NonClientRegionChangedEventArgs extends WebView2.Base {
		static IID := '{AB71D500-0820-4A52-809C-48DB04FF93BF}'
		RegionKind => (ComCall(3, this, 'int*', &value := 0), value)
	}
	class Notification extends WebView2.Base {
		static IID := '{B7434D98-6BC8-419D-9DA5-FB5A96D4DACD}'
		/** @param {(sender: WebView2.Notification, args: IUnknown) => void} eventHandler */
		add_CloseRequested(eventHandler) => (ComCall(3, this, 'ptr', eventHandler, 'int64*', &token := 0), token)
		remove_CloseRequested(token) => ComCall(4, this, 'int64', token)
		ReportShown() => ComCall(5, this)
		ReportClicked() => ComCall(6, this)
		ReportClosed() => ComCall(7, this)
		Body => (ComCall(8, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Direction => ComCall(9, this, 'int*', &value := 0)
		Language => (ComCall(10, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Tag => (ComCall(11, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		IconUri => (ComCall(12, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Title => (ComCall(13, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		BadgeUri => (ComCall(14, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		BodyImageUri => (ComCall(15, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		ShouldRenotify => (ComCall(16, this, 'int*', &value := 0), value)
		RequiresInteraction => (ComCall(17, this, 'int*', &value := 0), value)
		IsSilent => (ComCall(18, this, 'int*', &value := 0), value)
		Timestamp => (ComCall(19, this, 'double*', &value := 0), value)
		GetVibrationPattern() {
			ComCall(20, this, 'uint*', &count := 0, 'ptr*', &pvi := 0)
			(vibrationPattern := []).Capacity := count
			loop count
				vibrationPattern.Push(NumGet(pvi, 'int64')), pvi += 8
			return vibrationPattern
		}
	}
	class NotificationReceivedEventArgs extends WebView2.Base {
		static IID := '{1512DD5B-5514-4F85-886E-21C3A4C9CFE6}'
		SenderOrigin => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Notification => (ComCall(4, this, 'ptr*', value := WebView2.Notification()), value)
		Handled {
			set => ComCall(5, this, 'int', Value)
			get => (ComCall(6, this, 'int*', &value := 0), value)
		}
		GetDeferral() => (ComCall(7, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
	}
	class ObjectCollection extends WebView2.ObjectCollectionView {
		static IID := '{5cfec11c-25bd-4e8d-9e1a-7acdaeeec047}'
		RemoveValueAtIndex(index) => ComCall(5, this, 'uint', index)
		InsertValueAtIndex(index, value) => ComCall(6, this, 'uint', index, 'ptr', value)
	}
	class ObjectCollectionView extends WebView2.List {
		static IID := '{0f36fd87-4f69-4415-98da-888f89fb9a33}'
		Count => (ComCall(3, this, 'uint*', &value := 0), value)
		GetValueAtIndex(index) => (ComCall(4, this, 'uint', index, 'ptr*', value := WebView2.Base()), value)
	}
	class PermissionRequestedEventArgs extends WebView2.Base {
		static IID := '{973ae2ef-ff18-4894-8fb2-3c758f046810}'
		Uri => (ComCall(3, this, 'ptr*', &uri := 0), CoTaskMem_String(uri))
		PermissionKind => (ComCall(4, this, 'int*', &permissionKind := 0), permissionKind)	; COREWEBVIEW2_PERMISSION_KIND
		IsUserInitiated => (ComCall(5, this, 'int*', &isUserInitiated := 0), isUserInitiated)
		State {
			get => (ComCall(6, this, 'int*', &state := 0), state)	; COREWEBVIEW2_PERMISSION_STATE
			set => ComCall(7, this, 'int', Value)
		}
		GetDeferral() => (ComCall(8, this, 'ptr*', deferral := WebView2.Deferral()), deferral)

		static IID_2 := '{74d7127f-9de6-4200-8734-42d6fb4ff741}'
		Handled {
			get => (ComCall(9, this, 'int*', &handled := 0), handled)
			set => ComCall(10, this, 'int', Value)
		}

		static IID_3 := '{e61670bc-3dce-4177-86d2-c629ae3cb6ac}'
		SavesInProfile {
			get => (ComCall(11, this, 'int*', &value := 0), value)
			set => ComCall(12, this, 'int', Value)
		}
	}
	class PermissionSetting extends WebView2.Base {
		static IID := '{792b6eca-5576-421c-9119-74ebb3a4ffb3}'
		PermissionKind => (ComCall(3, this, 'int*', &value := 0), value)	; COREWEBVIEW2_PERMISSION_KIND
		PermissionOrigin => (ComCall(4, this, 'int*', &value := 0), CoTaskMem_String(value))
		PermissionState => (ComCall(5, this, 'int*', &value := 0), value)	; COREWEBVIEW2_PERMISSION_STATE
	}
	class PermissionSettingCollectionView extends WebView2.List {
		static IID := '{f5596f62-3de5-47b1-91e8-a4104b596b96}'
		GetValueAtIndex(index) => (ComCall(3, this, 'ptr*', permissionSetting := WebView2.PermissionSetting()), permissionSetting)
		Count => (ComCall(4, this, 'uint*', &value := 0), value)
	}
	class PointerInfo extends WebView2.Base {
		static IID := '{e6995887-d10d-4f5d-9359-4ce46e4f96b9}'
		PointerKind {
			get => (ComCall(3, this, 'uint*', &pointerKind := 0), pointerKind)
			set => ComCall(4, this, 'uint', Value)
		}
		PointerId {
			get => (ComCall(5, this, 'uint*', &pointerId := 0), pointerId)
			set => ComCall(6, this, 'uint', Value)
		}
		FrameId {
			get => (ComCall(7, this, 'uint*', &frameId := 0), frameId)
			set => ComCall(8, this, 'uint', Value)
		}
		PointerFlags {
			get => (ComCall(9, this, 'uint*', &pointerFlags := 0), pointerFlags)
			set => ComCall(10, this, 'uint', Value)
		}
		PointerDeviceRect {
			get => (ComCall(11, this, 'ptr', pointerDeviceRect := WebView2.RECT()), pointerDeviceRect)
			set => (A_PtrSize = 8 ? ComCall(12, this, 'ptr', Value) : ComCall(12, this, 'int64', NumGet(Value, 'int64'), 'int64', NumGet(Value, 8, 'int64')))
		}
		DisplayRect {
			get => (ComCall(13, this, 'ptr', displayRect := WebView2.RECT()), displayRect)
			set => (A_PtrSize = 8 ? ComCall(14, this, 'ptr', Value) : ComCall(14, this, 'int64', NumGet(Value, 'int64'), 'int64', NumGet(Value, 8, 'int64')))
		}
		PixelLocation {
			get => (ComCall(15, this, 'int64*', &pixelLocation := 0), pixelLocation)
			set => ComCall(16, this, 'int64', Value)
		}
		HimetricLocation {
			get => (ComCall(17, this, 'int64*', &himetricLocation := 0), himetricLocation)
			set => ComCall(18, this, 'int64', Value)
		}
		PixelLocationRaw {
			get => (ComCall(19, this, 'int64*', &pixelLocationRaw := 0), pixelLocationRaw)
			set => ComCall(20, this, 'int64', Value)
		}
		HimetricLocationRaw {
			get => (ComCall(21, this, 'int64*', &himetricLocationRaw := 0), himetricLocationRaw)
			set => ComCall(22, this, 'int64', Value)
		}
		Time {
			get => (ComCall(23, this, 'uint*', &time := 0), time)
			set => ComCall(24, this, 'uint', Value)
		}
		HistoryCount {
			get => (ComCall(25, this, 'uint*', &historyCount := 0), historyCount)
			set => ComCall(26, this, 'uint', Value)
		}
		InputData {
			get => (ComCall(27, this, 'int*', &inputData := 0), inputData)
			set => ComCall(28, this, 'int', Value)
		}
		KeyStates {
			get => (ComCall(29, this, 'uint*', &keyStates := 0), keyStates)
			set => ComCall(30, this, 'uint', Value)
		}
		PerformanceCount {
			get => (ComCall(31, this, 'uint64*', &performanceCount := 0), performanceCount)
			set => ComCall(32, this, 'uint64', Value)
		}
		ButtonChangeKind {
			get => (ComCall(33, this, 'int*', &buttonChangeKind := 0), buttonChangeKind)
			set => ComCall(34, this, 'int', Value)
		}
		PenFlags {
			get => (ComCall(35, this, 'uint*', &penFLags := 0), penFLags)
			set => ComCall(36, this, 'uint', Value)
		}
		PenMask {
			get => (ComCall(37, this, 'uint*', &penMask := 0), penMask)
			set => ComCall(38, this, 'uint', Value)
		}
		PenPressure {
			get => (ComCall(39, this, 'uint*', &penPressure := 0), penPressure)
			set => ComCall(40, this, 'uint', Value)
		}
		PenRotation {
			get => (ComCall(41, this, 'uint*', &penRotation := 0), penRotation)
			set => ComCall(42, this, 'uint', Value)
		}
		PenTiltX {
			get => (ComCall(43, this, 'int*', &penTiltX := 0), penTiltX)
			set => ComCall(44, this, 'int', Value)
		}
		PenTiltY {
			get => (ComCall(45, this, 'int*', &penTiltY := 0), penTiltY)
			set => ComCall(46, this, 'int', Value)
		}
		TouchFlags {
			get => (ComCall(47, this, 'uint*', &touchFlags := 0), touchFlags)
			set => ComCall(48, this, 'uint', Value)
		}
		TouchMask {
			get => (ComCall(49, this, 'uint*', &touchMask := 0), touchMask)
			set => ComCall(50, this, 'uint', Value)
		}
		TouchContact {
			get => (ComCall(51, this, 'ptr', touchContact := WebView2.RECT()), touchContact)
			set => (A_PtrSize = 8 ? ComCall(52, this, 'ptr', Value) : ComCall(52, this, 'int64', NumGet(Value, 'int64'), 'int64', NumGet(Value, 8, 'int64')))
		}
		TouchContactRaw {
			get => (ComCall(53, this, 'ptr', touchContactRaw := WebView2.RECT()), touchContactRaw)
			set => (A_PtrSize = 8 ? ComCall(54, this, 'ptr', Value) : ComCall(54, this, 'int64', NumGet(Value, 'int64'), 'int64', NumGet(Value, 8, 'int64')))
		}
		TouchOrientation {
			get => (ComCall(55, this, 'uint*', &touchOrientation := 0), touchOrientation)
			set => ComCall(56, this, 'uint', Value)
		}
		TouchPressure {
			get => (ComCall(57, this, 'uint*', &touchPressure := 0), touchPressure)
			set => ComCall(58, this, 'uint', Value)
		}
	}
	class PrintSettings extends WebView2.Base {
		static IID := '{377f3721-c74e-48ca-8db1-df68e51d60e2}'
		Orientation {
			get => (ComCall(3, this, 'int*', &orientation := 0), orientation)
			set => ComCall(4, this, 'int', Value)
		}
		ScaleFactor {
			get => (ComCall(5, this, 'double*', &scaleFactor := 0), scaleFactor)
			set => ComCall(6, this, 'double', Value)
		}
		PageWidth {
			get => (ComCall(7, this, 'double*', &pageWidth := 0), pageWidth)
			set => ComCall(8, this, 'double', Value)
		}
		PageHeight {
			get => (ComCall(9, this, 'double*', &pageHeight := 0), pageHeight)
			set => ComCall(10, this, 'double', Value)
		}
		MarginTop {
			get => (ComCall(11, this, 'double*', &marginTop := 0), marginTop)
			set => ComCall(12, this, 'double', Value)
		}
		MarginBottom {
			get => (ComCall(13, this, 'double*', &marginBottom := 0), marginBottom)
			set => ComCall(14, this, 'double', Value)
		}
		MarginLeft {
			get => (ComCall(15, this, 'double*', &marginLeft := 0), marginLeft)
			set => ComCall(16, this, 'double', Value)
		}
		MarginRight {
			get => (ComCall(17, this, 'double*', &marginRight := 0), marginRight)
			set => ComCall(18, this, 'double', Value)
		}
		ShouldPrintBackgrounds {
			get => (ComCall(19, this, 'int*', &shouldPrintBackgrounds := 0), shouldPrintBackgrounds)
			set => ComCall(20, this, 'int', Value)
		}
		ShouldPrintSelectionOnly {
			get => (ComCall(21, this, 'int*', &shouldPrintSelectionOnly := 0), shouldPrintSelectionOnly)
			set => ComCall(22, this, 'int', Value)
		}
		ShouldPrintHeaderAndFooter {
			get => (ComCall(23, this, 'int*', &shouldPrintHeaderAndFooter := 0), shouldPrintHeaderAndFooter)
			set => ComCall(24, this, 'int', Value)
		}
		HeaderTitle {
			get => (ComCall(25, this, 'ptr*', &headerTitle := 0), CoTaskMem_String(headerTitle))
			set => ComCall(26, this, 'wstr', Value)
		}
		FooterUri {
			get => (ComCall(27, this, 'ptr*', &footerUri := 0), CoTaskMem_String(footerUri))
			set => ComCall(28, this, 'wstr', Value)
		}

		static IID_2 := '{CA7F0E1F-3484-41D1-8C1A-65CD44A63F8D}'
		PageRanges {
			get => (ComCall(29, this, 'ptr*', &value := 0), CoTaskMem_String(value))
			set => ComCall(30, this, 'wstr', Value)
		}
		PagesPerSide {
			get => (ComCall(31, this, 'int*', &value := 0), value)
			set => ComCall(32, this, 'int', Value)
		}
		Copies {
			get => (ComCall(33, this, 'int*', &value := 0), value)
			set => ComCall(34, this, 'int', Value)
		}
		Collation {
			get => (ComCall(35, this, 'int*', &value := 0), value)	; COREWEBVIEW2_PRINT_COLLATION
			set => ComCall(36, this, 'int', Value)
		}
		ColorMode {
			get => (ComCall(37, this, 'int*', &value := 0), value)	; COREWEBVIEW2_PRINT_COLOR_MODE
			set => ComCall(38, this, 'int', Value)
		}
		Duplex {
			get => (ComCall(39, this, 'int*', &value := 0), value)	; COREWEBVIEW2_PRINT_DUPLEX
			set => ComCall(40, this, 'int', Value)
		}
		MediaSize {
			get => (ComCall(41, this, 'int*', &value := 0), value)	; COREWEBVIEW2_PRINT_MEDIA_SIZE
			set => ComCall(42, this, 'int', Value)
		}
		PrinterName {
			get => (ComCall(43, this, 'ptr*', &value := 0), CoTaskMem_String(value))
			set => ComCall(44, this, 'wstr', Value)
		}
	}
	class ProcessExtendedInfo extends WebView2.Base {
		static IID := '{af4c4c2e-45db-11ee-be56-0242ac120002}'
		ProcessInfo => (ComCall(3, this, 'ptr*', processInfo := WebView2.ProcessInfo()), processInfo)
		AssociatedFrameInfos => (ComCall(3, this, 'ptr*', frames := WebView2.FrameInfoCollection()), frames)
	}
	class ProcessExtendedInfoCollection extends WebView2.List {
		static IID := '{32efa696-407a-11ee-be56-0242ac120002}'
		Count => (ComCall(3, this, 'uint*', &count := 0), count)
		GetValueAtIndex(index) => (ComCall(4, this, 'uint', index, 'ptr*', processInfo := WebView2.ProcessExtendedInfo()), processInfo)
	}
	class ProcessInfo extends WebView2.Base {
		static IID := '{84FA7612-3F3D-4FBF-889D-FAD000492D72}'
		ProcessId => (ComCall(3, this, 'int*', &value := 0), value)
		Kind => (ComCall(4, this, 'int*', &kind := 0), kind)	; COREWEBVIEW2_PROCESS_KIND
	}
	class ProcessInfoCollection extends WebView2.List {
		static IID := '{402B99CD-A0CC-4FA5-B7A5-51D86A1D2339}'
		Count => (ComCall(3, this, 'uint*', &count := 0), count)
		GetValueAtIndex(index) => (ComCall(4, this, 'uint', index, 'ptr*', processInfo := WebView2.ProcessInfo()), processInfo)
	}
	class Profile extends WebView2.Base {
		static IID := '{79110ad3-cd5d-4373-8bc3-c60658f17a5f}'
		ProfileName => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		IsInPrivateModeEnabled => (ComCall(4, this, 'int*', &value := 0), value)
		ProfilePath => (ComCall(5, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		DefaultDownloadFolderPath {
			get => (ComCall(6, this, 'ptr*', &value := 0), CoTaskMem_String(value))
			set => ComCall(7, this, 'wstr', Value)
		}
		PreferredColorScheme {
			get => (ComCall(8, this, 'int*', &value := 0), value)	; COREWEBVIEW2_PREFERRED_COLOR_SCHEME
			set => ComCall(9, this, 'int', Value)
		}

		static IID_2 := '{fa740d4b-5eae-4344-a8ad-74be31925397}'
		/** @returns {Promise<void>} */
		ClearBrowsingDataAsync(dataKinds) => (ComCall(10, this, 'int', dataKinds, 'ptr', WebView2.AsyncHandler(&p)), p)	; COREWEBVIEW2_BROWSING_DATA_KINDS
		/** @returns {Promise<void>} */
		ClearBrowsingDataInTimeRangeAsync(dataKinds, startTime, endTime) => (ComCall(11, this, 'int', dataKinds, 'double', startTime, 'double', endTime, 'ptr', WebView2.AsyncHandler(&p)), p)	; COREWEBVIEW2_BROWSING_DATA_KINDS
		/** @returns {Promise<void>} */
		ClearBrowsingDataAllAsync() => (ComCall(12, this, 'ptr', WebView2.AsyncHandler(&p)), p)

		static IID_3 := '{B188E659-5685-4E05-BDBA-FC640E0F1992}'
		PreferredTrackingPreventionLevel {
			get => (ComCall(13, this, 'int*', &value := 0), value)	; COREWEBVIEW2_TRACKING_PREVENTION_LEVEL
			set => ComCall(14, this, 'int', Value)
		}

		static IID_4 := '{8F4ae680-192e-4eC8-833a-21cfadaef628}'
		/** @returns {Promise<void>} */
		SetPermissionStateAsync(permissionKind, origin, state) => (ComCall(15, this, 'int', permissionKind, 'wstr', origin, 'int', state, 'ptr', WebView2.AsyncHandler(&p)), p)	; COREWEBVIEW2_PERMISSION_KIND,, COREWEBVIEW2_PERMISSION_STATE
		/** @returns {Promise<WebView2.PermissionSettingCollectionView>} */
		GetNonDefaultPermissionSettingsAsync() => (ComCall(16, this, 'ptr', WebView2.AsyncHandler(&p, WebView2.PermissionSettingCollectionView)), p)

		static IID_5 := '{2EE5B76E-6E80-4DF2-BCD3-D4EC3340A01B}'
		CookieManager => (ComCall(17, this, 'ptr*', cookieManager := WebView2.CookieManager()), cookieManager)

		static IID_6 := '{BD82FA6A-1D65-4C33-B2B4-0393020CC61B}'
		IsPasswordAutosaveEnabled {
			get => (ComCall(18, this, 'int*', &value := 0), value)
			set => ComCall(19, this, 'int', Value)
		}
		IsGeneralAutofillEnabled {
			get => (ComCall(20, this, 'int*', &value := 0), value)
			set => ComCall(21, this, 'int', Value)
		}

		static IID_7 := '{7b4c7906-a1aa-4cb4-b723-db09f813d541}'
		/** @returns {Promise<WebView2.BrowserExtension>} */
		AddBrowserExtensionAsync(extensionFolderPath) => (ComCall(22, this, 'wstr', extensionFolderPath, 'ptr', WebView2.AsyncHandler(&p, WebView2.BrowserExtension)), p)
		/** @returns {Promise<WebView2.BrowserExtensionList>} */
		GetBrowserExtensionsAsync() => (ComCall(23, this, 'ptr', WebView2.AsyncHandler(&p, WebView2.BrowserExtensionList)), p)

		static IID_8 := '{fbf70c2f-eb1f-4383-85a0-163e92044011}'
		Delete() => ComCall(24, this)
		/** @param {(sender: WebView2.Profile, args: IUnknown) => void} eventHandler */
		add_Deleted(eventHandler) => (ComCall(25, this, 'ptr', eventHandler, 'int64*', &token := 0), token)
		remove_Deleted(token) => ComCall(26, this, 'int64', token)
	}
	class ProcessFailedEventArgs extends WebView2.Base {
		static IID := '{8155a9a4-1474-4a86-8cae-151b0fa6b8ca}'
		ProcessFailedKind => (ComCall(3, this, 'int*', &processFailedKind := 0), processFailedKind)	; COREWEBVIEW2_PROCESS_FAILED_KIND

		static IID_2 := '{4dab9422-46fa-4c3e-a5d2-41d2071d3680}'
		Reason => (ComCall(4, this, 'int*', &reason := 0), reason)	; COREWEBVIEW2_PROCESS_FAILED_REASON
		ExitCode => (ComCall(5, this, 'int*', &exitCode := 0), exitCode)
		ProcessDescription => (ComCall(6, this, 'ptr*', &processDescription := 0), CoTaskMem_String(processDescription))
		FrameInfosForFailedProcess => (ComCall(7, this, 'ptr*', frames := WebView2.FrameInfoCollection()), frames)

		static IID_3 := '{ab667428-094d-5fd1-b480-8b4c0fdbdf2f}'
		FailureSourceModulePath => (ComCall(8, this, 'ptr*', &value := 0), CoTaskMem_String(value))
	}
	class RegionRectCollectionView extends WebView2.List {
		static IID := '{333353B8-48BF-4449-8FCC-22697FAF5753}'
		Count => (ComCall(3, this, 'uint*', &value := 0), value)
		GetValueAtIndex(index) => (ComCall(4, this, 'uint', index, 'ptr', value := WebView2.RECT()), value)
	}
	class SaveAsUIShowingEventArgs extends WebView2.Base {
		static IID := '{55902952-0e0d-5aaa-a7d0-e833cdb34f62}'
		ContentMimeType => (ComCall(3, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Cancel {
			set => ComCall(4, this, 'int', Value)
			get => (ComCall(5, this, 'int*', &value := 0), value)
		}
		SuppressDefaultDialog {
			set => ComCall(6, this, 'int', Value)
			get => (ComCall(7, this, 'int*', &value := 0), value)
		}
		GetDeferral() => (ComCall(8, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
		SaveAsFilePath {
			set => ComCall(9, this, 'wstr', Value)
			get => (ComCall(10, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		}
		AllowReplace {
			set => ComCall(11, this, 'int', Value)
			get => (ComCall(12, this, 'int*', &value := 0), value)
		}
		Kind {
			set => ComCall(13, this, 'int', Value)
			get => (ComCall(14, this, 'int*', &value := 0), value)
		}
	}
	class SaveFileSecurityCheckStartingEventArgs extends WebView2.Base {
		static IID := '{cf4ff1d1-5a67-5660-8d63-ef699881ea65}'
		CancelSave {
			get => (ComCall(3, this, 'int*', &value := 0), value)
			set => ComCall(4, this, 'int', Value)
		}
		DocumentOriginUri => (ComCall(5, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		FileExtension => (ComCall(6, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		FilePath => (ComCall(7, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		SuppressDefaultPolicy {
			get => (ComCall(8, this, 'int*', &value := 0), value)
			set => ComCall(9, this, 'int', Value)
		}
		GetDeferral() => (ComCall(10, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
	}
	class ScreenCaptureStartingEventArgs extends WebView2.Base {
		static IID := '{892c03fd-aee3-5eba-a1fa-6fd2f6484b2b}'
		Cancel {
			get => (ComCall(3, this, 'int*', &value := 0), value)
			set => ComCall(4, this, 'int', Value)
		}
		Handled {
			get => (ComCall(5, this, 'int*', &value := 0), value)
			set => ComCall(6, this, 'int', Value)
		}
		OriginalSourceFrameInfo => (ComCall(7, this, 'ptr*', value := WebView2.FrameInfo()), value)
		GetDeferral() => (ComCall(8, this, 'ptr*', value := WebView2.Deferral()), value)
	}
	class ScriptDialogOpeningEventArgs extends WebView2.Base {
		static IID := '{7390bb70-abe0-4843-9529-f143b31b03d6}'
		Uri => (ComCall(3, this, 'ptr*', &uri := 0), CoTaskMem_String(uri))
		Kind => (ComCall(4, this, 'int*', &kind := 0), kind)	; COREWEBVIEW2_SCRIPT_DIALOG_KIND
		Message => (ComCall(5, this, 'ptr*', &message := 0), CoTaskMem_String(message))
		Accept() => ComCall(6, this)
		DefaultText => (ComCall(7, this, 'ptr*', &defaultText := 0), CoTaskMem_String(defaultText))
		ResultText {
			get => (ComCall(8, this, 'ptr*', &resultText := 0), CoTaskMem_String(resultText))
			set => ComCall(9, this, 'wstr', Value)
		}
		GetDeferral() => (ComCall(10, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
	}
	class ScriptException extends WebView2.Base {
		static IID := '{054DAE00-84A3-49FF-BC17-4012A90BC9FD}'
		LineNumber => (ComCall(3, this, 'uint*', &value := 0), value)
		ColumnNumber => (ComCall(4, this, 'uint*', &value := 0), value)
		Name => (ComCall(5, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		Message => (ComCall(6, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		ToJson => (ComCall(7, this, 'ptr*', &value := 0), CoTaskMem_String(value))
	}
	class ServerCertificateErrorDetectedEventArgs extends WebView2.Base {
		static IID := '{012193ED-7C13-48FF-969D-A84C1F432A14}'
		ErrorStatus => (ComCall(3, this, 'int*', &value := 0), value)
		RequestUri => (ComCall(4, this, 'ptr*', &value := 0), CoTaskMem_String(value))
		ServerCertificate => (ComCall(5, this, 'ptr*', value := WebView2.Certificate()), value)
		Action {
			get => (ComCall(6, this, 'int*', &value := 0), value)	; COREWEBVIEW2_SERVER_CERTIFICATE_ERROR_ACTION
			set => ComCall(7, this, 'int', Value)
		}
		GetDeferral() => (ComCall(8, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
	}
	class Settings extends WebView2.Base {
		static IID := '{e562e4f0-d7fa-43ac-8d71-c05150499f00}'
		IsScriptEnabled {
			get => (ComCall(3, this, 'int*', &isScriptEnabled := 0), isScriptEnabled)
			set => ComCall(4, this, 'int', Value)
		}
		IsWebMessageEnabled {
			get => (ComCall(5, this, 'int*', &isWebMessageEnabled := 0), isWebMessageEnabled)
			set => ComCall(6, this, 'int', Value)
		}
		AreDefaultScriptDialogsEnabled {
			get => (ComCall(7, this, 'int*', &areDefaultScriptDialogsEnabled := 0), areDefaultScriptDialogsEnabled)
			set => ComCall(8, this, 'int', Value)
		}
		IsStatusBarEnabled {
			get => (ComCall(9, this, 'int*', &isStatusBarEnabled := 0), isStatusBarEnabled)
			set => ComCall(10, this, 'int', Value)
		}
		AreDevToolsEnabled {
			get => (ComCall(11, this, 'int*', &areDevToolsEnabled := 0), areDevToolsEnabled)
			set => ComCall(12, this, 'int', Value)
		}
		AreDefaultContextMenusEnabled {
			get => (ComCall(13, this, 'int*', &enabled := 0), enabled)
			set => ComCall(14, this, 'int', Value)
		}
		AreHostObjectsAllowed {
			get => (ComCall(15, this, 'int*', &allowed := 0), allowed)
			set => ComCall(16, this, 'int', Value)
		}
		IsZoomControlEnabled {
			get => (ComCall(17, this, 'int*', &enabled := 0), enabled)
			set => ComCall(18, this, 'int', Value)
		}
		IsBuiltInErrorPageEnabled {
			get => (ComCall(19, this, 'int*', &enabled := 0), enabled)
			set => ComCall(20, this, 'int', Value)
		}

		static IID_2 := '{ee9a0f68-f46c-4e32-ac23-ef8cac224d2a}'
		UserAgent {
			get => (ComCall(21, this, 'ptr*', &userAgent := 0), CoTaskMem_String(userAgent))
			set => ComCall(22, this, 'wstr', Value)
		}

		static IID_3 := '{fdb5ab74-af33-4854-84f0-0a631deb5eba}'
		AreBrowserAcceleratorKeysEnabled {
			get => (ComCall(23, this, 'int*', &areBrowserAcceleratorKeysEnabled := 0), areBrowserAcceleratorKeysEnabled)
			set => ComCall(24, this, 'int', Value)
		}

		static IID_4 := '{cb56846c-4168-4d53-b04f-03b6d6796ff2}'
		IsPasswordAutosaveEnabled {
			get => (ComCall(25, this, 'int*', &value := 0), value)
			set => ComCall(26, this, 'int', Value)
		}
		IsGeneralAutofillEnabled {
			get => (ComCall(27, this, 'int*', &value := 0), value)
			set => ComCall(28, this, 'int', Value)
		}

		static IID_5 := '{183e7052-1d03-43a0-ab99-98e043b66b39}'
		IsPinchZoomEnabled {
			get => (ComCall(29, this, 'int*', &enabled := 0), enabled)
			set => ComCall(30, this, 'int', Value)
		}

		static IID_6 := '{11cb3acd-9bc8-43b8-83bf-f40753714f87}'
		IsSwipeNavigationEnabled {
			get => (ComCall(31, this, 'int*', &enabled := 0), enabled)
			set => ComCall(32, this, 'int', Value)
		}

		static IID_7 := '{488dc902-35ef-42d2-bc7d-94b65c4bc49c}'
		HiddenPdfToolbarItems {
			get => (ComCall(33, this, 'int*', &hidden_pdf_toolbar_items := 0), hidden_pdf_toolbar_items)	; COREWEBVIEW2_PDF_TOOLBAR_ITEMS
			set => ComCall(34, this, 'int', Value)
		}

		static IID_8 := '{9e6b0e8f-86ad-4e81-8147-a9b5edb68650}'
		IsReputationCheckingRequired {
			get => (ComCall(35, this, 'int*', &value := 0), value)
			set => ComCall(36, this, 'int', Value)
		}

		static IID_9 := '{0528A73B-E92D-49F4-927A-E547DDDAA37D}'
		IsNonClientRegionSupportEnabled {
			get => (ComCall(37, this, 'int*', &enabled := 0), enabled)
			set => ComCall(38, this, 'int', Value)
		}

	}
	class SharedBuffer extends WebView2.Base {
		static IID := '{B747A495-0C6F-449E-97B8-2F81E9D6AB43}'
		Size => (ComCall(3, this, 'uint64', &value := 0), value)
		Buffer => (ComCall(4, this, 'ptr*', &value := 0), value)
		OpenStream() => (ComCall(5, this, 'ptr*', value := WebView2.Stream()), value)
		FileMappingHandle => (ComCall(6, this, 'ptr*', &value := 0), value)
		Close() => ComCall(7, this)
	}
	class SourceChangedEventArgs extends WebView2.Base {
		static IID := '{31e0e545-1dba-4266-8914-f63848a1f7d7}'
		IsNewDocument => (ComCall(3, this, 'int*', &isNewDocument := 0), isNewDocument)
	}
	class Stream extends WebView2.Base {
		ToBuffer() {
			DllCall('shlwapi\IStream_Reset', 'ptr', this)
			DllCall('shlwapi\IStream_Size', 'ptr', this, 'uint64*', &sz := 0)
			DllCall('shlwapi\IStream_Read', 'ptr', this, 'ptr', buf := Buffer(sz), 'uint', sz)
			return buf
		}
		ToString(encoding := 'utf-8') => StrGet(this.ToBuffer(), encoding)
	}
	class StringCollection extends WebView2.List {
		static IID := '{f41f3f8a-bcc3-11eb-8529-0242ac130003}'
		Count => (ComCall(3, this, 'uint*', &value := 0), value)
		GetValueAtIndex(index) => (ComCall(4, this, 'uint', index, 'ptr*', &value := 0), CoTaskMem_String(value))
	}
	class WebMessageReceivedEventArgs extends WebView2.Base {
		static IID := '{0f99a40c-e962-4207-9e92-e3d542eff849}'
		Source => (ComCall(3, this, 'ptr*', &source := 0), CoTaskMem_String(source))
		WebMessageAsJson => (ComCall(4, this, 'ptr*', &webMessageAsJson := 0), CoTaskMem_String(webMessageAsJson))
		TryGetWebMessageAsString() => (ComCall(5, this, 'ptr*', &webMessageAsString := 0), CoTaskMem_String(webMessageAsString))

		static IID_2 := '{06fc7ab7-c90c-4297-9389-33ca01cf6d5e}'
		AdditionalObjects => (ComCall(6, this, 'ptr*', value := WebView2.ObjectCollectionView()), value)
	}
	class WebResourceRequest extends WebView2.Base {
		static IID := '{97055cd4-512c-4264-8b5f-e3f446cea6a5}'
		Uri {
			get => (ComCall(3, this, 'ptr*', &uri := 0), CoTaskMem_String(uri))
			set => ComCall(4, this, 'wstr', Value)
		}
		Method {
			get => (ComCall(5, this, 'ptr*', &method := 0), CoTaskMem_String(method))
			set => ComCall(6, this, 'wstr', Value)
		}
		Content {
			get => (ComCall(7, this, 'ptr*', content := WebView2.Stream()), content)
			set => ComCall(8, this, 'ptr', Value)
		}
		Headers => (ComCall(9, this, 'ptr*', headers := WebView2.HttpRequestHeaders()), headers)
	}
	class WebResourceRequestedEventArgs extends WebView2.Base {
		static IID := '{453e667f-12c7-49d4-be6d-ddbe7956f57a}'
		Request => (ComCall(3, this, 'ptr*', request := WebView2.WebResourceRequest()), request)
		Response {
			get => (ComCall(4, this, 'ptr*', response := WebView2.WebResourceResponse()), response)
			set => ComCall(5, this, 'ptr', Value)
		}
		GetDeferral() => (ComCall(6, this, 'ptr*', deferral := WebView2.Deferral()), deferral)
		ResourceContext => (ComCall(7, this, 'int*', &context := 0), context)	; COREWEBVIEW2_WEB_RESOURCE_CONTEXT

		static IID_2 := '{9C562C24-B219-4D7F-92F6-B187FBBADD56}'
		RequestedSourceKind => (ComCall(8, this, 'int*', &requestedSourceKind := 0), requestedSourceKind)	; COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS
	}
	class WebResourceResponse extends WebView2.Base {
		static IID := '{aafcc94f-fa27-48fd-97df-830ef75aaec9}'
		Content {
			get => (ComCall(3, this, 'ptr*', content := WebView2.Stream()), content)
			set => ComCall(4, this, 'ptr', Value)
		}
		Headers => (ComCall(5, this, 'ptr*', headers := WebView2.HttpResponseHeaders()), headers)
		StatusCode {
			get => (ComCall(6, this, 'int*', &statusCode := 0), statusCode)
			set => ComCall(7, this, 'int', Value)
		}
		ReasonPhrase {
			get => (ComCall(8, this, 'ptr*', &reasonPhrase := 0), CoTaskMem_String(reasonPhrase))
			set => ComCall(9, this, 'wstr', Value)
		}
	}
	class WebResourceResponseReceivedEventArgs extends WebView2.Base {
		static IID := '{D1DB483D-6796-4B8B-80FC-13712BB716F4}'
		Request => (ComCall(3, this, 'ptr*', request := WebView2.WebResourceRequest()), request)
		Response => (ComCall(4, this, 'ptr*', response := WebView2.WebResourceResponseView()), response)
	}
	class WebResourceResponseView extends WebView2.Base {
		static IID := '{79701053-7759-4162-8F7D-F1B3F084928D}'
		Headers => (ComCall(3, this, 'ptr*', headers := WebView2.HttpResponseHeaders()), headers)
		StatusCode => (ComCall(4, this, 'int*', &statusCode := 0), statusCode)
		ReasonPhrase => (ComCall(5, this, 'ptr*', &reasonPhrase := 0), CoTaskMem_String(reasonPhrase))
		/** @returns {Promise<WebView2.Stream>} */
		GetContentAsync() => (ComCall(6, this, 'ptr', WebView2.AsyncHandler(&p, WebView2.Stream)), p)
	}
	class WindowFeatures extends WebView2.Base {
		static IID := '{5eaf559f-b46e-4397-8860-e422f287ff1e}'
		HasPosition => (ComCall(3, this, 'int*', &value := 0), value)
		HasSize => (ComCall(4, this, 'int*', &value := 0), value)
		Left => (ComCall(5, this, 'uint*', &value := 0), value)
		Top => (ComCall(6, this, 'uint*', &value := 0), value)
		Height => (ComCall(7, this, 'uint*', &value := 0), value)
		Width => (ComCall(8, this, 'uint*', &value := 0), value)
		ShouldDisplayMenuBar => (ComCall(9, this, 'int*', &value := 0), value)
		ShouldDisplayStatus => (ComCall(10, this, 'int*', &value := 0), value)
		ShouldDisplayToolbar => (ComCall(11, this, 'int*', &value := 0), value)
		ShouldDisplayScrollBars => (ComCall(12, this, 'int*', &value := 0), value)
	}
	;#endregion

	;#region structs
	class PHYSICAL_KEY_STATUS extends Buffer {
		__New() => super.__New(24)
		RepeatCount {
			get => NumGet(this, 'uint')
			set => NumPut('uint', Value, this)
		}
		ScanCode {
			get => NumGet(this, 4, 'uint')
			set => NumPut('uint', Value, this, 4)
		}
		IsExtendedKey {
			get => NumGet(this, 8, 'int')
			set => NumPut('int', Value, this, 8)
		}
		IsMenuKeyDown {
			get => NumGet(this, 12, 'int')
			set => NumPut('int', Value, this, 12)
		}
		WasKeyDown {
			get => NumGet(this, 16, 'int')
			set => NumPut('int', Value, this, 16)
		}
		IsKeyReleased {
			get => NumGet(this, 20, 'int')
			set => NumPut('int', Value, this, 20)
		}
	}
	class RECT extends Buffer {
		__New() => super.__New(16)
		left {
			get => NumGet(this, 'int')
			set => NumPut('int', Value, this)
		}
		top {
			get => NumGet(this, 4, 'int')
			set => NumPut('int', Value, this, 4)
		}
		right {
			get => NumGet(this, 8, 'int')
			set => NumPut('int', Value, this, 8)
		}
		bottom {
			get => NumGet(this, 12, 'int')
			set => NumPut('int', Value, this, 12)
		}
	}
	;#endregion

	;#region constants
	static BOUNDS_MODE := { USE_RAW_PIXELS: 0, USE_RASTERIZATION_SCALE: 1 }
	static BROWSER_PROCESS_EXIT_KIND := { NORMAL: 0, FAILED: 1 }
	static BROWSING_DATA_KINDS := { FILE_SYSTEMS: (1 << 0), INDEXED_DB: (1 << 1), LOCAL_STORAGE: (1 << 2), WEB_SQL: (1 << 3), CACHE_STORAGE: (1 << 4), ALL_DOM_STORAGE: (1 << 5), COOKIES: (1 << 6), ALL_SITE: (1 << 7), DISK_CACHE: (1 << 8), DOWNLOAD_HISTORY: (1 << 9), GENERAL_AUTOFILL: (1 << 10), PASSWORD_AUTOSAVE: (1 << 11), BROWSING_HISTORY: (1 << 12), SETTINGS: (1 << 13), ALL_PROFILE: (1 << 14), SERVICE_WORKERS: (1 << 15) }
	static CAPTURE_PREVIEW_IMAGE_FORMAT := { PNG: 0, JPEG: 1 }
	static CHANNEL_SEARCH_KIND := { MOST_STABLE: 0, LEAST_STABLE: 1 }
	static CLIENT_CERTIFICATE_KIND := { SMART_CARD: 0, PIN: 1, OTHER: 2 }
	static CONTEXT_MENU_ITEM_KIND := { COMMAND: 0, CHECK_BOX: 1, RADIO: 2, SEPARATOR: 3, SUBMENU: 4 }
	static CONTEXT_MENU_TARGET_KIND := { PAGE: 0, IMAGE: 1, SELECTED_TEXT: 2, AUDIO: 3, VIDEO: 4 }
	static COOKIE_SAME_SITE_KIND := { NONE: 0, LAX: 1, STRICT: 2 }
	static DEFAULT_DOWNLOAD_DIALOG_CORNER_ALIGNMENT := { TOP_LEFT: 0, TOP_RIGHT: 1, BOTTOM_LEFT: 2, BOTTOM_RIGHT: 3 }
	static DOWNLOAD_INTERRUPT_REASON := { NONE: 0, FILE_FAILED: 1, FILE_ACCESS_DENIED: 2, FILE_NO_SPACE: 3, FILE_NAME_TOO_LONG: 4, FILE_TOO_LARGE: 5, FILE_MALICIOUS: 6, FILE_TRANSIENT_ERROR: 7, FILE_BLOCKED_BY_POLICY: 8, FILE_SECURITY_CHECK_FAILED: 9, FILE_TOO_SHORT: 10, FILE_HASH_MISMATCH: 11, NETWORK_FAILED: 12, NETWORK_TIMEOUT: 13, NETWORK_DISCONNECTED: 14, NETWORK_SERVER_DOWN: 15, NETWORK_INVALID_REQUEST: 16, SERVER_FAILED: 17, SERVER_NO_RANGE: 18, SERVER_BAD_CONTENT: 19, SERVER_UNAUTHORIZED: 20, SERVER_CERTIFICATE_PROBLEM: 21, SERVER_FORBIDDEN: 22, SERVER_UNEXPECTED_RESPONSE: 23, SERVER_CONTENT_LENGTH_MISMATCH: 24, SERVER_CROSS_ORIGIN_REDIRECT: 25, USER_CANCELED: 26, USER_SHUTDOWN: 27, USER_PAUSED: 28, DOWNLOAD_PROCESS_CRASHED: 29 }
	static DOWNLOAD_STATE := { IN_PROGRESS: 0, INTERRUPTED: 1, COMPLETED: 2 }
	static FAVICON_IMAGE_FORMAT := { PNG: 0, JPEG: 1 }
	static FILE_SYSTEM_HANDLE_KIND := { FILE: 0, DIRECTORY: 1 }
	static FILE_SYSTEM_HANDLE_PERMISSION := { READ_ONLY: 0, READ_WRITE: 1 }
	static FRAME_KIND := { UNKNOWN: 0, MAIN_FRAME: 1, IFRAME: 2, EMBED: 3, OBJECT: 4 }
	static HOST_RESOURCE_ACCESS_KIND := { DENY: 0, ALLOW: 1, DENY_CORS: 2 }
	static KEY_EVENT_KIND := { KEY_DOWN: 0, KEY_UP: 1, SYSTEM_KEY_DOWN: 2, SYSTEM_KEY_UP: 3 }
	static MEMORY_USAGE_TARGET_LEVEL := { NORMAL: 0, LOW: 1 }
	static MOUSE_EVENT_KIND := { HORIZONTAL_WHEEL: 0x20e, LEFT_BUTTON_DOUBLE_CLICK: 0x203, LEFT_BUTTON_DOWN: 0x201, LEFT_BUTTON_UP: 0x202, LEAVE: 0x2a3, MIDDLE_BUTTON_DOUBLE_CLICK: 0x209, MIDDLE_BUTTON_DOWN: 0x207, MIDDLE_BUTTON_UP: 0x208, MOVE: 0x200, RIGHT_BUTTON_DOUBLE_CLICK: 0x206, RIGHT_BUTTON_DOWN: 0x204, RIGHT_BUTTON_UP: 0x205, WHEEL: 0x20a, X_BUTTON_DOUBLE_CLICK: 0x20d, X_BUTTON_DOWN: 0x20b, X_BUTTON_UP: 0x20c, NON_CLIENT_RIGHT_BUTTON_DOWN: 0xa4, NON_CLIENT_RIGHT_BUTTON_UP: 0xa5 }
	static MOUSE_EVENT_VIRTUAL_KEYS := { NONE: 0, LEFT_BUTTON: 0x1, RIGHT_BUTTON: 0x2, SHIFT: 0x4, CONTROL: 0x8, MIDDLE_BUTTON: 0x10, X_BUTTON1: 0x20, X_BUTTON2: 0x40 }
	static MOVE_FOCUS_REASON := { PROGRAMMATIC: 0, NEXT: 1, PREVIOUS: 2 }
	static NAVIGATION_KIND := { RELOAD: 0, BACK_OR_FORWARD: 1, NEW_DOCUMENT: 2 }
	static NON_CLIENT_REGION_KIND := { NOWHERE: 0, CLIENT: 1, CAPTION: 2, MINIMIZE: 8, MAXIMIZE: 9, LOSE: 20 }
	static PDF_TOOLBAR_ITEMS := { ITEMS_NONE: 0, ITEMS_SAVE: 0x1, ITEMS_PRINT: 0x2, ITEMS_SAVE_AS: 0x4, ITEMS_ZOOM_IN: 0x8, ITEMS_ZOOM_OUT: 0x10, ITEMS_ROTATE: 0x20, ITEMS_FIT_PAGE: 0x40, ITEMS_PAGE_LAYOUT: 0x80, ITEMS_BOOKMARKS: 0x100, ITEMS_PAGE_SELECTOR: 0x200, ITEMS_SEARCH: 0x400, ITEMS_FULL_SCREEN: 0x800, ITEMS_MORE_SETTINGS: 0x1000 }
	static PERMISSION_KIND := { UNKNOWN_PERMISSION: 0, MICROPHONE: 1, CAMERA: 2, GEOLOCATION: 3, NOTIFICATIONS: 4, OTHER_SENSORS: 5, CLIPBOARD_READ: 6, MULTIPLE_AUTOMATIC_DOWNLOADS: 7, FILE_READ_WRITE: 8, AUTOPLAY: 9, LOCAL_FONTS: 10, MIDI_SYSTEM_EXCLUSIVE_MESSAGES: 11, WINDOW_MANAGEMENT: 12 }
	static PERMISSION_STATE := { DEFAULT: 0, ALLOW: 1, DENY: 2 }
	static POINTER_EVENT_KIND := { ACTIVATE: 0x24b, DOWN: 0x246, ENTER: 0x249, LEAVE: 0x24a, UP: 0x247, UPDATE: 0x245 }
	static PREFERRED_COLOR_SCHEME := { AUTO: 0, LIGHT: 1, DARK: 2 }
	static PRINT_COLLATION := { DEFAULT: 0, COLLATED: 1, UNCOLLATED: 2 }
	static PRINT_COLOR_MODE := { DEFAULT: 0, COLOR: 1, GRAYSCALE: 2 }
	static PRINT_DIALOG_KIND := { BROWSER: 0, SYSTEM: 1 }
	static PRINT_DUPLEX := { DEFAULT: 0, ONE_SIDED: 1, TWO_SIDED_LONG_EDGE: 2, TWO_SIDED_SHORT_EDGE: 3 }
	static PRINT_MEDIA_SIZE := { DEFAULT: 0, CUSTOM: 1 }
	static PRINT_ORIENTATION := { PORTRAIT: 0, LANDSCAPE: 1 }
	static PRINT_STATUS := { SUCCEEDED: 0, PRINTER_UNAVAILABLE: 1, OTHER_ERROR: 2 }
	static PROCESS_FAILED_KIND := { BROWSER_PROCESS_EXITED: 0, RENDER_PROCESS_EXITED: 1, RENDER_PROCESS_UNRESPONSIVE: 2, FRAME_RENDER_PROCESS_EXITED: 3, UTILITY_PROCESS_EXITED: 4, SANDBOX_HELPER_PROCESS_EXITED: 5, GPU_PROCESS_EXITED: 6, PPAPI_PLUGIN_PROCESS_EXITED: 7, PPAPI_BROKER_PROCESS_EXITED: 8, UNKNOWN_PROCESS_EXITED: 9 }
	static PROCESS_FAILED_REASON := { UNEXPECTED: 0, UNRESPONSIVE: 1, TERMINATED: 2, CRASHED: 3, LAUNCH_FAILED: 4, OUT_OF_MEMORY: 5, PROFILE_DELETED: 6 }
	static PROCESS_KIND := { BROWSER: 0, RENDERER: 1, UTILITY: 2, SANDBOX_HELPER: 3, GPU: 4, PPAPI_PLUGIN: 5, PPAPI_BROKER: 6 }
	static RELEASE_CHANNELS := { NONE: 0, STABLE: 1, BETA: 2, DEV: 4, CANARY: 8 }
	static SAVE_AS_KIND := { DEFAULT: 0, HTML_ONLY: 1, SINGLE_FILE: 2, COMPLETE: 3 }
	static SAVE_AS_UI_RESULT := { SUCCESS: 0, INVALID_PATH: 1, FILE_ALREADY_EXISTS: 2, KIND_NOT_SUPPORTED: 3, CANCELLED: 4 }
	static SCRIPT_DIALOG_KIND := { ALERT: 0, CONFIRM: 1, PROMPT: 2, BEFOREUNLOAD: 3 }
	static SCROLLBAR_STYLE := { DEFAULT: 0, FLUENT_OVERLAY: 1 }
	static SERVER_CERTIFICATE_ERROR_ACTION := { ALWAYS_ALLOW: 0, CANCEL: 1, DEFAULT: 2 }
	static SHARED_BUFFER_ACCESS := { READ_ONLY: 0, READ_WRITE: 1 }
	static TEXT_DIRECTION_KIND := { DEFAULT: 0, LEFT_TO_RIGHT: 1, RIGHT_TO_LEFT: 2 }
	static TRACKING_PREVENTION_LEVEL := { NONE: 0, BASIC: 1, BALANCED: 2, STRICT: 3 }
	static WEB_ERROR_STATUS := { UNKNOWN: 0, CERTIFICATE_COMMON_NAME_IS_INCORRECT: 1, CERTIFICATE_EXPIRED: 2, CLIENT_CERTIFICATE_CONTAINS_ERRORS: 3, CERTIFICATE_REVOKED: 4, CERTIFICATE_IS_INVALID: 5, SERVER_UNREACHABLE: 6, TIMEOUT: 7, ERROR_HTTP_INVALID_SERVER_RESPONSE: 8, CONNECTION_ABORTED: 9, CONNECTION_RESET: 10, DISCONNECTED: 11, CANNOT_CONNECT: 12, HOST_NAME_NOT_RESOLVED: 13, OPERATION_CANCELED: 14, REDIRECT_FAILED: 15, UNEXPECTED_ERROR: 16, VALID_AUTHENTICATION_CREDENTIALS_REQUIRED: 17, VALID_PROXY_AUTHENTICATION_REQUIRED: 18 }
	static WEB_RESOURCE_CONTEXT := { ALL: 0, DOCUMENT: 1, STYLESHEET: 2, IMAGE: 3, MEDIA: 4, FONT: 5, SCRIPT: 6, XML_HTTP_REQUEST: 7, FETCH: 8, TEXT_TRACK: 9, EVENT_SOURCE: 10, WEBSOCKET: 11, MANIFEST: 12, SIGNED_EXCHANGE: 13, PING: 14, CSP_VIOLATION_REPORT: 15, OTHER: 16 }
	static WEB_RESOURCE_REQUEST_SOURCE_KINDS := { NONE: 0, DOCUMENT: 1, SHARED_WORKER: 2, SERVICE_WORKER: 4, ALL: 0Xffffffff }
	;#endregion
}

CoTaskMem_String(ptr) {
	s := StrGet(ptr), DllCall('ole32\CoTaskMemFree', 'ptr', ptr)
	return s
}

class ComVar extends Buffer {
	/**
	 * Construction VARIANT struct, `ptr` property points to the address, `__Item` property returns var's Value
	 * @param vVal Values that need to be wrapped, supports String, Integer, Double, Array, ComValue, ComObjArray
	 * ### example
	 * `var1 := ComVar('string'), MsgBox(var1[])`
	 * 
	 * `var2 := ComVar([1,2,3,4], , true)`
	 * 
	 * `var3 := ComVar(ComValue(0xb, -1))`
	 * @param vType Variant's type, VT_VARIANT(default)
	 * @param convert Convert AHK's array to ComObjArray
	 */
	static Call(vVal := 0, vType := 0xC, convert := false) {
		static size := 8 + 2 * A_PtrSize
		if vVal is ComVar
			return vVal
		var := super(size, 0), IsObject(vVal) && vType := 0xC
		var.ref := ref := ComValue(0x4000 | vType, var.Ptr + (vType = 0xC ? 0 : 8))
		if convert && (vVal is Array) {
			switch Type(vVal[1]) {
				case "Integer": vType := 3
				case "String": vType := 8
				case "Float": vType := 5
				case "ComValue", "ComObject": vType := ComObjType(vVal[1])
				default: vType := 0xC
			}
			ComObjFlags(ref[] := obj := ComObjArray(vType, vVal.Length), i := -1)
			for v in vVal
				obj[++i] := v
		} else ref[] := vVal
		if vType & 0xC
			var.IsVariant := 1
		return var
	}
	__Delete() => DllCall("oleaut32\VariantClear", "ptr", this)
	__Item {
		get => this.ref[]
		set => this.ref[] := Value
	}
	Type {
		get => NumGet(this, "ushort")
		set {
			if (!this.IsVariant)
				throw PropertyError("VarType is not VT_VARIANT, Type is read-only.", -2)
			NumPut("ushort", Value, this)
		}
	}
	static Prototype.IsVariant := 0
	static Prototype.ref := 0
}

class Promise {
	static Prototype.status := 'pending'
	/** @type {T} */
	static Prototype.result := ''
	static Prototype.thrown := false

	/**
	 * @param {(resolve [,reject]) => void} executor A callback used to initialize the promise. This callback is passed two arguments:
	 * a resolve callback used to resolve the promise with a value or the result of another promise,
	 * and a reject callback used to reject the promise with a provided reason or error.
	 * - resolve(data) => void
	 * - reject(err) => void
	 */
	__New(executor) {
		this.callbacks := []
		try
			(executor.MaxParams = 1) ? executor(resolve) : executor(resolve, reject)
		catch Any as e
			reject(e)
		resolve(value := '') {
			if value is Promise {
				if !ObjHasOwnProp(value, 'status') {
					if this !== value
						return value.onCompleted(resolve)
					this.status := 'rejected', this.result := ValueError('Chaining cycle detected for promise', -1)
				} else if this
					this.status := value.status, this.result := value.result
				else return
			} else if this
				this.status := 'fulfilled', this.result := value
			else return
			SetTimer(task.Bind(this), -1), this := 0
		}
		reject(reason?) {
			if !this
				return
			this.status := 'rejected', this.result := reason ?? Error(, -1)
			SetTimer(task.Bind(this), -1), this := 0
		}
		static task(this) {
			for cb in this.DeleteProp('callbacks')
				cb(this)
			else if !ObjHasOwnProp(this, 'thrown') && this.status == 'rejected' && this.thrown := true
				throw this.result
		}
	}
	; __Delete() => OutputDebug('del: ' ObjPtr(this) '`n')

	/**
	 * Attaches a callback that is invoked when the Promise is completed (fulfilled or rejected).
	 * @param {(value: Promise) => void} callback The callback to execute when the Promise is completed.
	 * @returns {void}
	 */
	onCompleted(callback) {
		ObjHasOwnProp(this, 'callbacks') ? this.callbacks.Push(callback) : nextTick(this, callback)
		static nextTick(this, callback) => SetTimer(() => callback(this), -1)
	}
	/**
	 * Attaches callbacks for the resolution and/or rejection of the Promise.
	 * @param {(value) => void} onfulfilled The callback to execute when the Promise is resolved.
	 * @param {(reason) => void} onrejected The callback to execute when the Promise is rejected.
	 * @returns {void}
	 */
	onSettled(onfulfilled, onrejected := Promise.throw) {
		this.onCompleted(val => (val.status == 'fulfilled' ? onfulfilled : onrejected)(val.result))
	}
	/**
	 * Attaches callbacks for the resolution and/or rejection of the Promise.
	 * @param {(value) => Any} onfulfilled The callback to execute when the Promise is resolved.
	 * @param {(reason) => Any} onrejected The callback to execute when the Promise is rejected.
	 * @returns {Promise} A Promise for the completion of which ever callback is executed.
	 */
	then(onfulfilled, onrejected := Promise.throw) {
		return Promise(executor)
		executor(resolve, reject) {
			this.onCompleted(task)
			task(p1) {
				try
					resolve((p1.status == 'fulfilled' ? onfulfilled : onrejected)(p1.result))
				catch Any as e
					reject(e)
			}
		}
	}
	/**
	 * Attaches a callback for only the rejection of the Promise.
	 * @param {(reason) => Any} onrejected The callback to execute when the Promise is rejected.
	 * @returns {Promise} A Promise for the completion of the callback.
	 */
	catch(onrejected) => this.then(val => val, onrejected)
	/**
	 * Attaches a callback that is invoked when the Promise is settled (fulfilled or rejected).
	 * The resolved value cannot be modified from the callback.
	 * @param {() => void} onfinally The callback to execute when the Promise is settled (fulfilled or rejected).
	 * @returns {Promise} A Promise for the completion of the callback.
	 */
	finally(onfinally) => this.then(
		val => (onfinally(), val),
		err => (onfinally(), (Promise.throw)(err))
	)
	/**
	 * Waits for a promise to be completed.
	 * @returns {T}
	 */
	await2(timeout := -1) {
		end := A_TickCount + timeout, old := Critical(0)
		try {
			while (pending := !ObjHasOwnProp(this, 'status')) && (timeout < 0 || A_TickCount < end)
				Sleep(1)
		} finally Critical(old)
		if !pending && this.status == 'fulfilled'
			return this.result
		throw pending ? TimeoutError() : (this.thrown := true) && this.result
	}
	/**
	 * Waits for a promise to be completed.
	 * Wake up only when a system event or timeout occurs, which takes up less cpu time.
	 * @returns {T}
	 */
	await(timeout := -1) {
		static hEvent := DllCall('CreateEvent', 'ptr', 0, 'int', 1, 'int', 0, 'ptr', 0, 'ptr')
		static __del := { Ptr: hEvent, __Delete: this => DllCall('CloseHandle', 'ptr', this) }
		static msg := Buffer(4 * A_PtrSize + 16)
		t := A_TickCount, r := 258, old := Critical(0)
		while (pending := !ObjHasOwnProp(this, 'status')) && timeout &&
			(DllCall('PeekMessage', 'ptr', msg, 'ptr', 0, 'uint', 0, 'uint', 0, 'uint', 0) ||
				1 == r := DllCall('MsgWaitForMultipleObjects', 'uint', 1, 'ptr*', hEvent,
					'int', 0, 'uint', timeout, 'uint', 7423, 'uint'))
			Sleep(-1), (timeout < 0) || timeout := Max(timeout - A_TickCount + t, 0)
		Critical(old)
		if !pending && this.status == 'fulfilled'
			return this.result
		throw pending ? r == 0xffffffff ? OSError() : TimeoutError() : (this.thrown := true) && this.result
	}
	static throw() {
		throw this
	}
	/**
	 * Creates a new resolved promise for the provided value.
	 * @param value The value the promise was resolved.
	 * @returns {Promise} A new resolved Promise.
	 */
	static resolve(value) => { base: this.Prototype, result: value, status: 'fulfilled' }
	/**
	 * Creates a new rejected promise for the provided reason.
	 * @param reason The reason the promise was rejected.
	 * @returns {Promise} A new rejected Promise.
	 */
	static reject(reason) => Promise((_, reject) => reject(reason))
	/**
	 * Creates a Promise that is resolved with an array of results when all of the provided Promises
	 * resolve, or rejected when any Promise is rejected.
	 * @param {Array} promises An array of Promises.
	 * @returns {Promise<Array>} A new Promise.
	 */
	static all(promises) {
		return Promise(executor)
		executor(resolve, reject) {
			res := [], count := res.Length := promises.Length
			resolve2 := (index, val) => (res[index] := val, !--count && resolve(res))
			for val in promises {
				if val is Promise
					val.onSettled(resolve2.Bind(A_Index), reject)
				else resolve2(A_Index, val)
			} else resolve(res)
		}
	}
	/**
	 * Creates a Promise that is resolved with an array of results when all
	 * of the provided Promises resolve or reject.
	 * @param {Array} promises An array of Promises.
	 * @returns {Promise<Array<{status: String, result: Any}>>} A new Promise.
	 */
	static allSettled(promises) {
		return Promise(executor)
		executor(resolve, reject) {
			res := [], count := res.Length := promises.Length
			callback := (index, val) => (res[index] := { result: val.result, status: val.status }, !--count && resolve(res))
			for val in promises {
				if val is Promise
					val.onCompleted(callback.Bind(A_Index))
				else res[A_Index] := { result: val, status: 'fulfilled' }, !--count && resolve(res)
			} else resolve(res)
		}
	}
	/**
	 * The any function returns a promise that is fulfilled by the first given promise to be fulfilled, or rejected with an AggregateError containing an array of rejection reasons if all of the given promises are rejected. It resolves all elements of the passed iterable to promises as it runs this algorithm.
	 * @param {Array<Promise>} promises An array of Promises.
	 * @returns {Promise} A new Promise.
	 */
	static any(promises) {
		return Promise(executor)
		executor(resolve, reject) {
			errs := [], count := errs.Length := promises.Length
			reject2 := (index, err) => (errs[index] := err, !--count && (
				err := Error('All promises were rejected'), err.errors := errs, reject(err)))
			for val in promises
				val.onSettled(resolve, reject2.Bind(A_Index))
		}
	}
	/**
	 * Creates a Promise that is resolved or rejected when any of the provided Promises are resolved or rejected.
	 * @param {Array} promises An array of Promises.
	 * @returns {Promise} A new Promise.
	 */
	static race(promises) {
		return Promise(executor)
		executor(resolve, reject) {
			for val in promises
				if val is Promise
					val.onSettled(resolve, reject)
				else return resolve(val)
		}
	}
	static try(fn) {
		try {
			val := fn()
			return Promise.resolve(val)
		} catch Any as e
			return Promise.reject(e)
	}
	/**
	 * Creates a new Promise and returns it in an object, along with its resolve and reject functions. 
	 * @returns {{ promise: Promise, resolve: (data) => void, reject: (err) => void }}
	 */
	static withResolvers() {
		local resolvers := 0
		resolvers.promise := Promise((resolve, reject) => resolvers := { resolve: resolve, reject: reject })
		return resolvers
	}
}

class WebViewToo {
	static ScriptTimeoutMs := 12000
	static Template := {}
	static Template.Framework := "
	(
		<!DOCTYPE html>
		<html>
			<head>
				<meta http-equiv="X-UA-Compatible" content="IE=edge">
				<style>{2}</style>
			</head>

			<body>
				<div class="main">{1}</div>
				<script>{3}</script>
			</body>
		</html>
	)"

	static Template.Css := "html, body {width: 100%; height: 100%;margin: 0; padding: 0;font-family: sans-serif;} body {display: flex;flex-direction: column;} .main {flex-grow: 1;overflow: hidden;}"
	static Template.Name := "Template.html"
	static Template.Html := "<iframe style='height:100%;width:100%;border:0;' src='https://the-codingman.github.io/WebViewToo'></iframe>"
	static Template.JavaScript := ""

	static UniqueId => WebViewToo.CreateUniqueID()
	static CreateUniqueId() {
		SplitPath(A_ScriptName, , , , &OutNAmeNoExt)
		Loop Parse, OutNAmeNoExt {
			Id .= Mod(A_Index, 3) ? Format("{:X}", Ord(A_LoopField)) : "-" Format("{:X}", Ord(A_LoopField))
		}
		return RTrim(StrLower(Id), "-")
	}
	static TempDir := A_Temp "\" WebViewToo.UniqueId
	static DllPath := WebViewToo.TempDir "\" (A_PtrSize * 8) "bit\WebView2Loader.dll"

	__New(Html := WebViewToo.Template.Html, Css := WebViewToo.Template.Css, JavaScript := WebViewToo.Template.JavaScript, CustomCaption := False, SharedEnvironment := 0, InitializationTimeout := 12000) {
		this.Gui := Gui("+Resize")
		this.Gui.BackColor := "000000"
		this.CustomCaption := CustomCaption
		this.Gui.MarginX := this.Gui.MarginY := 0
		this.LastKnownX := this.LastKnownY := this.LastKnownWidth := this.LastKnownHeight := 0
		this.Gui.Add("Text", "x0 y0 w100 h100 vWebViewTooContainer BackgroundTrans", "If you can see this, something went wrong.")
		this.Gui.Show("Hide x-32000 y-32000 w100 h100")
		container := this.Gui["WebViewTooContainer"].Hwnd
		try {
			controller := IsObject(SharedEnvironment)
				? SharedEnvironment.CreateCoreWebView2ControllerAsync(container)
				: WebView2.CreateControllerAsync(container, , , , A_IsCompiled ? WebViewToo.DllPath : "WebView2Loader.dll")
			this.wvc := controller.await2(InitializationTimeout)
			this.IsVisible := 1, this.wv := this.wvc.CoreWebView2, this.IsNonClientRegionSupportEnabled := 1
			this.Gui.OnEvent("Size", this.Size.Bind(this))
			bridge := this.wv.InjectAhkComponent()
			bridge.await2(InitializationTimeout)
		} catch as err {
			if err is TimeoutError {
				if IsSet(bridge)
					bridge.onCompleted((*) => 0)
				else if IsSet(controller)
					controller.onSettled(CloseUnusedController, (*) => 0)
			}
			try this.wvc.Close()
			try this.Gui.Destroy()
			throw err
		}
		this.AddCallbackToScript("Close", this.Close)
		this.AddCallbackToScript("Restore", this.Restore)
		this.AddCallbackToScript("Minimize", this.Minimize)
		this.AddCallbackToScript("Maximize", this.Maximize)
		A_IsCompiled ? (this.EnableInternalLoading()) : 0
		OnExit(this.OnExit := ObjBindMethod(this, "Destroy"), 1)
		this.NavigateToString(Format(WebViewToo.Template.Framework, Html, Css, JavaScript))
		if (this.CustomCaption) {
			this.CustomCaptionBarInit()
		}

		CloseUnusedController(value) {
			try value.Close()
		}
	}

	__Delete() {
		;Placeholder for later on
	}

	;-------------------------------------------------------------------------------------------
	;Static WebViewToo Methods
	static ConvertColor(RGB) => (RGB := RGB ~= "^0x" ? RGB : "0x" RGB, (((RGB & 0xFF) << 16) | (RGB & 0xFF00) | (RGB >> 16 & 0xFF)) << 8 | 0xFF) ;Must be a string

	static CreateFileFromResource(ResourceName, DestinationDir := WebViewToo.TempDir) { ;Create a file from an installed resource -- works like a dynamic `FileInstall()`
		if (!A_IsCompiled) {
			return
		}

		ResourceName := StrReplace(ResourceName, "/", "\")
		SplitPath(ResourceName, &OutFileName, &OutDir, &OutExt)
		ResourceType := OutExt = "bmp" || OutExt = "dib" ? 2 : OutExt = "ico" ? 14 : OutExt = "htm" || OutExt = "html" || OutExt = "mht" ? 23 : OutExt = "manifest" ? 24 : 10
		Module := DllCall("GetModuleHandle", "Ptr", 0, "Ptr")
		Resource := DllCall("FindResource", "Ptr", Module, "Str", ResourceName, "UInt", ResourceType, "Ptr")
		ResourceSize := DllCall("SizeofResource", "Ptr", Module, "Ptr", Resource)
		ResourceData := DllCall("LoadResource", "Ptr", Module, "Ptr", Resource, "Ptr")
		ConvertedData := DllCall("LockResource", "Ptr", ResourceData, "Ptr")
		TextData := StrGet(ConvertedData, ResourceSize, "UTF-8")

		if (!DirExist(DestinationDir "\" OutDir)) {
			DirCreate(DestinationDir "\" OutDir)
		}

		if (FileExist(DestinationDir "\" ResourceName)) {
			ExistingFile := FileOpen(DestinationDir "\" ResourceName, "r")
			ExistingFile.RawRead(TempBuffer := Buffer(ResourceSize))
			ExistingFile.Close()
			if (DllCall("ntdll\memcmp", "Ptr", TempBuffer, "Ptr", ConvertedData, "Ptr", ResourceSize)) {
				FileSetAttrib("-R", DestinationDir "\" ResourceName)
				FileDelete(DestinationDir "\" ResourceName)
			}
		}

		if (!FileExist(DestinationDir "\" ResourceName)) {
			TempFile := FileOpen(DestinationDir "\" ResourceName, "w")
			TempFile.RawWrite(ConvertedData, ResourceSize)
			TempFile.Close()
			FileSetAttrib("+HR", DestinationDir "\" OutDir)
			FileSetAttrib("+HR", DestinationDir "\" ResourceName)
		}

		StartingPos := 1
		while (RegExMatch(TextData, "<script.*?src=[`"'](?!https)(.*?)[`"']>", &Match, StartingPos) || RegExMatch(TextData, "<link.*?href=[`"'](?!https)(.*?)[`"'] rel=`"stylesheet`">", &Match, StartingPos)) {
			WebViewToo.CreateFileFromResource(OutDir "\" StrReplace(Match[1], "/", "\"), DestinationDir)
			StartingPos := StrLen(Match[]) + Match.Pos
		}
	}

	static EscapeHtml(Text) => StrReplace(StrReplace(StrReplace(StrReplace(StrReplace(Text, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"), "`"", "&quot;"), "'", "&#039;")

	static EscapeJavaScript(Text) => StrReplace(StrReplace(StrReplace(Text, '\', '\\'), '"', '\"'), '`n', '\n')

	static ForEach(Obj, Parent := "Default", Depth := 0) {
		if (!IsObject(Obj) || (Type(Obj) = "ComObject")) {
			return
		}

		Output := ""
		for Key, Value, in Obj.OwnProps() {
			try Output .= "`n" Parent " >> " Key
			try Output .= ": " Value
			try Output .= WebViewToo.ForEach(Value, Parent " >> " Key, Depth + 1)
		}
		for Key, Value in base_props(Obj) {
			try Output .= "`n" Parent " >> " Key
			try Output .= ": " Value
			try Output .= WebViewToo.ForEach(Value, Parent " >> " Key, Depth + 1)
		}
		return Depth ? Output : Trim(Output, "`n")

		base_props(Obj) {
			iter := Obj.Base.OwnProps(), iter() ;skip `__Class`
			return next

			next(&Key, &Value, *) {
				while (iter(&Key))
					try if !((Value := Obj.%Key%) is Func)
						return true
				return false
			}
		}
	}

	static FormatHtml(FormatStr, Values*) {
		for Index, Value, in Values {
			Values[Index] := WebViewToo.EscapeHtml(Value)
		}
		return Format(FormatStr, Values*)
	}

	;-------------------------------------------------------------------------------------------
	;WebViewToo class assignments
	AddCallbackToScript(CallbackName, Callback) => this.AddHostObjectToScript(CallbackName, Callback.Bind(this)) ;Similar to `AddHostObjectToScript()`, but only registers a callback
	RemoveCallbackFromScript(CallbackName) => this.RemoveHostObjectFromScript(CallbackName) ;Removes a registered callback
	BorderColor {
		get => this.Border.Color
		set {
			this.Border.Color := Value
			if (this.CustomCaption) {
				this.Border.Gui.BackColor := Value
			}
		}
	}
	BorderMode {
		get => this.Border.Mode
		set {
			if (!this.CustomCaption) {
				return
			}

			OldMode := this.Border.Mode, this.Border.Mode := StrUpper(Value)
			if (this.Border.Mode = "OUTSET") {
				this.Border.Offset := 1
			} else if (this.Border.Mode = "MIDDLE") {
				this.Border.Offset := this.Border.Size / 2
			} else if (this.Border.Mode = "INSET") {
				this.Border.Offset := this.Border.Size
			} else if (this.Border.Mode = "OFF") {
				this.BorderHide()
			}
			this.BorderShow()
		}
	}
	BorderSize {
		/**
		 * A minimum BorderSize of 1 is required when using the CustomCaption
		 * This is what allows us to resize the window by grabbing the GUI border
		 **/
		get => this.Border.Size
		set {
			this.Border.Size := Value
			this.BorderMode := this.Border.Mode
			this.BorderShow()
		}
	}
	BorderTransparency {
		get => this.Border.Transparency
		set {
			WinSetTransparent(this.Border.Transparency := Value, this.Border.Gui.Hwnd)
		}
	}

	BorderHide() {
		WinSetTransparent(0, this.Border.Gui.Hwnd)
		this.Border.Hidden := 0, this.Border.Gui.Hide()
		WinSetTransparent(this.Border.Transparency, this.Border.Gui.Hwnd)
	}

	BorderShow() {
		if (!GetKeyState("LButton") && (this.Border.Mode != "OFF")) {
			SetTimer(this.Border.Timer, 0)
			this.Gui.GetClientPos(&X, &Y, &Width, &Height)
			this.Border.Hidden := 0, WinSetTransparent(0, this.Border.Gui.Hwnd), this.Border.Gui.Show("NoActivate")
			this.Border.Gui.Move(X - this.Border.Size + this.Border.Offset, Y - this.Border.Size + this.Border.Offset, Width + (this.Border.Size * 2) - (this.Border.Offset * 2), Height + (this.Border.Size * 2) - (this.Border.Offset * 2))
			RegionString := Format("0-0 {1}-0 {1}-{2} 0-{2} 0-0 {3}-{3} {4}-{3} {4}-{5} {3}-{5} {3}-{3}", Width + (this.Border.Size * 2), Height + (this.Border.Size * 2), this.Border.Size, Width + this.Border.Size - (this.Border.Offset * 2), Height + this.Border.Size - (this.Border.Offset * 2))
			WinSetRegion(RegionString, this.Border.Gui.Hwnd)
			WinSetTransparent(this.BorderTransparency, this.Border.Gui.Hwnd)
		}
	}

	Close() {
		if (!WinExist("ahk_id" this.Hwnd)) {
			return
		}

		if (this.CustomCaption) {
			this.Gui.GetPos(&X, &Y, &Width, &Height)
		} else {
			this.Gui.GetClientPos(&X, &Y, &Width, &Height)
		}
		this.LastKnownX := X, this.LastKnownY := Y, this.LastKnownWidth := Width, this.LastKnownHeight := Height
		WinClose("ahk_id" this.Hwnd)
	}

	CustomCaptionBarInit(Redraw := 1) {
		this.Border := { Gui: Gui("+Resize"), Size: 8, Transparency: 1, Hidden: 0, Mode: "OFF", Color: 0x999999, Timeout: 100, Timer: ObjBindMethod(this, "BorderShow") }
		this.BorderMode := "MIDDLE"
		this.Border.Gui.Opt("+Owner" this.Gui.Hwnd)
		this.Border.Gui.BackColor := this.Border.Color
		this.Border.Gui.Show("x-1000000 y-1000000 w0 h0 NoActivate")
		this.CustomCaption := true
		this.Gui.OnEvent("Close", (*) => this.BorderHide())
		this.Border.NCHITTEST := (OnMessage(WM_NCHITTEST := 0x0084, WM_NCHITTEST_HANDLER))
		WM_NCHITTEST_HANDLER(wParam, lParam, Msg, Hwnd) {
			if ((Hwnd = this.Gui.Hwnd) || (Hwnd = this.Border.Gui.Hwnd)) {
				Critical(-1)
				this.Gui.GetPos(&gX, &gY, &gWidth, &gHeight)
				X := lParam << 48 >> 48, Y := lParam << 32 >> 48, HL := X < gX + (this.Border.Size * 2), HR := X >= gX + gWidth - (this.Border.Size * 2), HT := Y < gY + (this.Border.Size * 2), HB := Y >= gy + gHeight - (this.Border.Size * 2)
				ReturnCode := HT && HL ? 0xD : HT && HR ? 0xE : HT ? 0xC : HB && HL ? 0x10 : HB && HR ? 0x11 : HB ? 0xF : HL ? 0xA : HR ? 0xB : 0
				if (ReturnCode)
					return ReturnCode
			}
		}
		this.Border.NCACTIVATE := (OnMessage(WM_NCACTIVATE := 0x0086, WM_NCACTIVATE_HANDLER))
		WM_NCACTIVATE_HANDLER(wParam, lParam, Msg, Hwnd) {
			if ((Hwnd = this.Gui.Hwnd) || (Hwnd = this.Border.Gui.Hwnd)) {
				return 1
			}
		}
		this.Border.NACCALCSIZE := (OnMessage(WM_NCCALSIZE := 0x0083, WM_NCCALCSIZE_HANDLER))
		WM_NCCALCSIZE_HANDLER(wParam, lParam, Msg, Hwnd) {
			if ((Hwnd = this.Gui.Hwnd) || (Hwnd = this.Border.Gui.Hwnd)) {
				; Fill client area when not maximized, else crop borders to prevent screen overhang.
				if (!DllCall("IsZoomed", "UPtr", Hwnd)) {
					return 0
				}

				; Query for the window's border size
				WindowInfo := Buffer(60, 0)
				NumPut("UInt", 60, WindowInfo), DllCall("GetWindowInfo", "UPtr", Hwnd, "Ptr", WindowInfo)
				CxWindowBorders := NumGet(WindowInfo, 48, "Int"), CyWindowBorders := NumGet(WindowInfo, 52, "Int")

				; Inset the client rect by the border size
				NumPut("Int", NumGet(lParam + 0, "Int") + CxWindowBorders, "Int", NumGet(lParam + 4, "Int") + CyWindowBorders, "Int", NumGet(lParam + 8, "Int") - CxWindowBorders, "Int", NumGet(lParam + 12, "Int") - CyWindowBorders, lParam)
				return 0
			}
		}
		this.Border.Move := (OnMessage(WM_MOVE := 0x0003, WM_MOVE_HANDLER))
		WM_MOVE_HANDLER(wParam, lParam, Msg, Hwnd) {
			if ((Hwnd = this.Gui.Hwnd) && (GetKeyState("LButton")) && (!this.Border.Hidden)) {
				this.BorderHide()
				SetTimer(this.Border.Timer, this.Border.Timeout)
			}
		}
		this.Border.NCLBUTTONDOWN := (OnMessage(WM_NCLBUTTONDOWN := 0x00A1, WM_NCLBUTTONDOWN_HANDLER))
		WM_NCLBUTTONDOWN_HANDLER(wParam, lParam, Msg, Hwnd) {
			if (Hwnd = this.Border.Gui.Hwnd) {
				PostMessage(WM_NCLBUTTONDOWN, wParam, lParam, this.Gui.Hwnd)
				return 0
			}
		}
		DllCall("Dwmapi.dll\DwmSetWindowAttribute", "Ptr", this.Gui.Hwnd, "UInt", DWMWA_WINDOW_CORNER_PREFERENCE := 33, "Ptr*", pvAttribute := 2, "UInt", 4) ;May not work or even cause errors on Win10
		if (Redraw) {
			this.GetClientPos(&X, &Y, &Width, &Height)
			this.Show("x-1000000 y-1000000 w" Width " h" Height (WinActive(this.Hwnd) ? "" : " NoActivate"))
			this.Move(X, Y, Width, Height)
		}
	}

	Debug() {
		this.OpenDevToolsWindow()
	}

	EnableGlobal() {
		this.NavigationStarting(InstallGlobal)
		InstallGlobal(ICoreWebView2, Args) {
			static AllInstalled := 0
			if ((Args.Uri ~= "^https://ahk.localhost/" || Args.Uri ~= "^file:///") && (!AllInstalled)) {
				ICoreWebView2.AddHostObjectToScript("global", { __Get: (this, name, *) => %name% }), AllInstalled := 1
			} else if (!(Args.Uri ~= "^https://ahk.localhost/" || Args.Uri ~= "^file:///") && (AllInstalled)) {
				ICoreWebView2.RemoveHostObjectFromScript("global"), AllInstalled := 0
			}
		}
	}

	EnableInternalLoading() {
		if (A_IsCompiled) {
			this.AddWebResourceRequestedFilter("https://ahk.localhost/*", 0)
			this.WebResourceRequested(CreateWebpageFromWebResource)
			CreateWebpageFromWebResource(ICoreWebView2, Args) {
				ResourceName := StrUpper(StrReplace(StrReplace(Args.Request.Uri, "https://ahk.localhost/", , , , 1), "/", "\"))
				SplitPath(ResourceName, &OutFileName, &OutDir, &OutExt)
				ResourceType := OutExt = "bmp" || OutExt = "dib" ? 2 : OutExt = "ico" ? 14 : OutExt = "htm" || OutExt = "html" || OutExt = "mht" ? 23 : OutExt = "manifest" ? 24 : 10
				Module := DllCall("GetModuleHandle", "Ptr", 0, "Ptr")
				Resource := DllCall("FindResource", "Ptr", Module, "Str", ResourceName, "UInt", ResourceType, "Ptr")
				if (!Resource) {
					return
				}
				ResourceSize := DllCall("SizeofResource", "Ptr", Module, "Ptr", Resource)
				ResourceData := DllCall("LoadResource", "Ptr", Module, "Ptr", Resource, "Ptr")
				ConvertedData := DllCall("LockResource", "Ptr", ResourceData, "Ptr")
				Args.Response := ICoreWebView2.Environment.CreateWebResourceResponse(WebView2.CreateMemStream(ResourceData, ResourceSize), 200, "OK", "") ;
			}
		}
	}

	Load(Filename) => this.Navigate(Filename ~= "^https?:\/\/" ? Filename : A_IsCompiled ? "https://ahk.localhost/" Filename : A_WorkingDir "\" Filename)

	SimplePrintToPdf(FileName := "", Orientation := "Portrait", Timeout := 5000) {
		Loop {
			FileName := FileSelect("S", tFileName := IsSet(FileName) ? FileName : "", , "*.pdf")
			if (FileName = "") {
				return CancelMsg()
			}

			SplitPath(FileName, &OutFileName, &OutDir, &OutExt)
			FileName := OutExt = "" ? FileName ".pdf" : Filename
			if (FileExist(FileName)) {
				Overwrite := OverwriteMsg()
				if (Overwrite = "No") {
					continue
				} else if (Overwrite = "Cancel") {
					return CancelMsg()
				}
			}
			break
		}

		Settings := this.Environment.CreatePrintSettings()
		Settings.Orientation := Orientation = "Portrait" ? WebView2.PRINT_ORIENTATION.PORTRAIT : WebView2.PRINT_ORIENTATION.LANDSCAPE
		PrintPromise := this.PrintToPdfAsync(FileName, Settings)
		try PrintPromise.await2(Timeout)
		if (!PrintPromise.Result) {
			ErrorMsg()
		} else {
			if (MsgBox("Would you like to open this PDF?", "Print to PDF", "262148") = "Yes") {
				Run(FileName)
			}
		}

		ErrorMsg() => MsgBox("An error occurred while attempting to save the file.`n" FileName, "Print to PDF", "262144")
		CancelMsg() => MsgBox("Print Canceled", "Print to PDF", "262144")
		OverwriteMsg() => MsgBox(OutFileName " already exist.`nWould you like to overwrite it?", "Confirm Save As", "262195")
	}

	Size(GuiObj, MinMax, Width, Height) {
		static LastCallTime := 0, Timeout := 25
		LastCallTime := A_TickCount
		SetTimer(TimeoutCheck, -Timeout)
		if (MinMax = 1) {
			if (this.CustomCaption) {
				this.BorderHide()
			}
			try this.ExecuteScriptAsync("document.body.classList.add('ahk-maximized')")
		} else if (MinMax != 1) {
			try this.ExecuteScriptAsync("document.body.classList.remove('ahk-maximized')")
		}

		if ((this.CustomCaption) && (MinMax != 1) && (!this.Border.Hidden)) {
			this.BorderHide()
			SetTimer(this.Border.Timer, this.Border.Timeout)
		}
		this.Gui["WebViewTooContainer"].Move(, , Width, Height)

		TimeoutCheck() {
			CurrentCallTime := A_TickCount
			if (CurrentCallTime - LastCallTime >= Timeout) {
				this.Fill()
			}
		}
	}

	;-------------------------------------------------------------------------------------------
	;Inherited GUI Methods
	Destroy(*) {
		if (!this.HasOwnProp("Gui") || !this.Gui) {
			return
		}

		try {
			if (this.HasOwnProp("OnExit") && this.OnExit)
				OnExit(this.OnExit, 0)
		}
		this.OnExit := 0
		if this.HasOwnProp("wvc")
			try this.wvc.Close() ;Close the WebView2Controller before destroying the Gui
		try this.Gui.Destroy()
		this.Gui := 0
		if (this.HasOwnProp("CustomCaption") && this.CustomCaption && this.HasOwnProp("Border") && IsObject(this.Border)) {
			try this.Border.Gui.Destroy()
			try this.Border.Gui := 0
			this.Border := 0
		}
	}

	Flash(Blink := True) {
		this.Gui.Flash(Blink)
	}

	GetClientPos(Params*) => this.Gui.GetClientPos(Params*)

	GetPos(Params*) => this.Gui.GetPos(Params*)

	Hide() {
		if (this.CustomCaption) {
			this.Gui.GetPos(&X, &Y, &Width, &Height)
		} else {
			this.Gui.GetClientPos(&X, &Y, &Width, &Height)
		}
		this.LastKnownX := X, this.LastKnownY := Y, this.LastKnownWidth := Width, this.LastKnownHeight := Height
		this.Gui.Hide()
		if (this.CustomCaption && !this.Border.Hidden) {
			this.BorderHide()
		}
	}

	Maximize() => this.Gui.Maximize()

	Minimize() => this.Gui.Minimize()

	Move(Params*) => this.Gui.Move(Params*)

	OnEvent(EventName, Callback, AddRemove := unset) {
		this.Gui.OnEvent(EventName, (p*) => (p[1] := this, Callback(p*)), AddRemove?)
	}

	Opt(Options) {
		this.Gui.Opt(Options)
	}

	Restore() => this.Gui.Restore()

	Show(Options := "", Title := this.Title) {
		if (!this.Gui) {
			throw Error("This WebViewToo does not have a window.", -1)
		}

		Width := RegExMatch(options, "w\s*\K\d+", &match) ? match[] : this.LastKnownWidth ? this.LastKnownWidth : A_ScreenWidth / 2
		Height := RegExMatch(options, "h\s*\K\d+", &match) ? match[] : this.LastKnownHeight ? this.LastKnownHeight : A_ScreenHeight / 2

		; AutoHotkey sizes the window incorrectly, trying to account for borders
		; that aren't actually there. Call the function AHK uses to offset and
		; apply the change in reverse to get the actual wanted size.
		if (this.CustomCaption) {
			rect := Buffer(16, 0)
			DllCall("AdjustWindowRectEx",
				"Ptr", rect,		; LPRECT lpRect
				"UInt", WinGetStyle(this.Gui),	; DWORD  dwStyle
				"UInt", 0,			; BOOL   bMenu
				"UInt", 0,			; DWORD  dwExStyle
				"UInt"				; BOOL
			)
			Width += (NumGet(rect, 0, "Int") - NumGet(rect, 8, "Int"))
			Height += (NumGet(rect, 4, "Int") - NumGet(rect, 12, "Int"))
		}
		this.Gui.Title := Title
		this.Gui.Show(Options " w" Width " h" Height)
		if (this.CustomCaption) {
			SetTimer(this.Border.Timer, this.Border.Timeout)
		}
	}

	;-------------------------------------------------------------------------------------------
	;Inherited GUI Properites
	BackColor {
		get => this.Gui.BackColor
		set => this.Gui.BackColor := Value
	}
	FocusedCtrl => this.Gui.FocusedCtrl
	Hwnd => this.Gui.Hwnd
	MarginX {
		get => this.Gui.MarginX
		set => this.Gui.MarginX := Value
	}
	MarginY {
		get => this.Gui.MarginY
		set => this.Gui.MarginY := Value
	}
	MenuBar {
		get => this.Gui.MenuBar
		set {
			if (!this.CustomCaption) {
				this.Gui.MenuBar := Value
			}
		}
	}
	Name {
		get => this.Gui.Name
		set => this.Gui.Name := Value
	}
	Title {
		get {
			if (!this.Gui) {
				return
			}

			return this.Gui.Title
		}
		set {
			if (!this.Gui) {
				return
			}

			this.Gui.Title := Value
			try this.ExecuteScriptAsync("document.querySelector('#ahkTitleBar').textContent = '" Value "'")
		}
	}

	;-------------------------------------------------------------------------------------------
	;Controller class assignments
	HasController {
		get {
			try return IsObject(this.wvc)
			return false
		}
	}

	Fill() {
		if this.HasController
			try this.wvc.Fill()
	}

	CoreWebView2 {
		get {
			if !this.HasController
				throw Error("WebView2 controller is not ready.", -1)
			return this.wvc.CoreWebView2
		}
	}
	IsVisible { ;Boolean => Determines whether to show or hide the WebView
		get => this.wvc.IsVisible
		set => this.wvc.IsVisible := Value
	}
	Bounds { ;Rectangle => Gets or sets the WebView bounds
		/**
		 * Returns a Buffer()
		 * You can extract the X, Y, Width, and Height using NumGet()
		 * X is at offset 0, Y at offset 4, Width at offset 8, Height at offset 12.
		 **/
		get => this.wvc.Bounds

		/**
		 * Value must be a Buffer(16) that you've inserted values into
		 * using NumPut(). See the above notes regarding the appropriate offsets.
		 **/
		set => this.wvc.Bounds := Value
	}
	Bounds(X?, Y?, Width?, Height?) { ;Get: Object with X, Y, Width, Height properties; Set:
		tBounds := this.wvc.Bounds
		if (IsSet(X) || IsSet(Y) || IsSet(Width) || IsSet(Height)) {
			IsSet(X) ? NumPut("Int", X, tBounds, 0) : 0
			IsSet(Y) ? NumPut("Int", Y, tBounds, 4) : 0
			IsSet(Width) ? NumPut("Int", Width, tBounds, 8) : 0
			IsSet(Height) ? NumPut("Int", Height, tBounds, 12) : 0
			this.Bounds := tBounds
		} else {
			return Bounds := {
				X: NumGet(tBounds, 0, "Int"),
				Y: NumGet(tBounds, 4, "Int"),
				Width: NumGet(tBounds, 8, "Int"),
				Height: NumGet(tBounds, 12, "Int")
			}
		}
	}
	ZoomFactor { ;Double => Gets or sets the zoom factor for the WebView
		get => this.wvc.ZoomFactor
		set => this.wvc.ZoomFactor := Value
	}
	ParentWindow { ;Integer => Gets the parent window provided by the app or sets the parent window that this WebView is using to render content
		get => this.wvc.ParentWindow ;Returns this.Gui["WebViewTooContainer"].Hwnd
		set => this.wvc.ParentWindow := Value ;Not recommened to use set => because it dettaches the WebView2 window and can break the software
	}
	DefaultBackgroundColor { ;HexColorCode => Gets or sets the WebView default background color.
		get {
			BGRA := Format("{:X}", this.wvc.DefaultBackgroundColor)
			return SubStr(BGRA, 5, 2) SubStr(BGRA, 3, 2) SubStr(BGRA, 1, 2)
		}
		set => this.wvc.DefaultBackgroundColor := WebViewToo.ConvertColor(Value)
	}

	/**
	 * RasterizationScale, ShouldDetectMonitorScaleChanges, and BoundsMode all work together
	 * If you want to use set => (RasterizationScale||ShouldDetectMonitorScaleChanges||BoundsMode)
	 * you will need to turn on DPI Awareness for your script by using the following DllCall
	 * DllCall("SetThreadDpiAwarenessContext", "ptr", -3, "ptr") ;**NOTE: DpiAwareness Now causes fatal error, good luck**
	 **/
	RasterizationScale { ;Double => Gets or sets the WebView rasterization scale
		get => this.wvc.RasterizationScale
		set => this.wvc.RasterizationScale := Value
	}
	ShouldDetectMonitorScaleChanges { ;Boolean => Determines whether the WebView will detect monitor scale changes
		get => this.wvc.ShouldDetectMonitorScaleChanges
		set => this.wvc.ShouldDetectMonitorScaleChanges := Value
	}
	BoundsMode { ;Boolean => Gets or sets the WebView bounds mode
		/**
		 * 0: UseRawPixels; Bounds property represents raw pixels. Physical size of Webview is not impacted by RasterizationScale
		 * 1: UseRasterizationScale; Bounds property represents logical pixels and the RasterizationScale property is used to get the physical size of the WebView.
		 **/
		get => this.wvc.BoundsMode
		set => this.wvc.BoundsMode := Value
	}
	AllowExternalDrop { ;Boolean => Gets or sets the WebView allow external drop property
		get => this.wvc.AllowExternalDrop
		set => this.wvc.AllowExternalDrop := Value
	}
	SetBoundsAndZoomFactor(Bounds, ZoomFactor) => this.wvc.SetBoundsAndZoomFactor(Bounds, ZoomFactor) ;Updates Bounds and ZoomFactor properties at the same time

	/**
	 * MoveFocus()
	 * 1: Next; Specifies that the focus is moved due to Tab traversal forward
	 * 2: Previous; Specifies that the focus is moved due to Tab traversal backward
	 * 0: Programmatic; Specifies that the code is setting focus into WebView
	 **/
	MoveFocus(Reason) => this.wvc.MoveFocus(Reason) ;Moves focus into WebView

	/**
	 * NotifyParentWindowPositionChanged()
	 * Notifies the WebView that the parent (or any ancestor) HWND moved
	 * Example: Calling this method updates dialog windows such as the DownloadDialog
	 **/
	NotifyParentWindowPositionChanged() => this.wvc.NotifyParentWindowPositionChanged()
	;-------------------------------------------------------------------------------------------
	;WebView2Core class assignments
	Settings => this.wv.Settings ;Returns Map() of Settings
	AreBrowserAcceleratorKeysEnabled { ;Boolean => Determines whether browser-specific accelerator keys are enabled
		get => this.Settings.AreBrowserAcceleratorKeysEnabled
		set => this.Settings.AreBrowserAcceleratorKeysEnabled := Value
	}
	AreDefaultContextMenusEnabled { ;Boolean => Determines whether the default context menus are shown to the user in WebView
		get => this.Settings.AreDefaultContextMenusEnabled
		set => this.Settings.AreDefaultContextMenusEnabled := Value
	}
	AreDefaultScriptDialogsEnabled { ;Boolean => Determines whether WebView renders the default JavaScript dialog box
		get => this.Settings.AreDefaultScriptDialogsEnabled
		set => this.Settings.AreDefaultScriptDialogsEnabled := Value
	}
	AreDevToolsEnabled { ;Boolean => Determines whether the user is able to use the context menu or keyboard shortcuts to open the DevTools window
		get => this.Settings.AreDevToolsEnabled
		set => this.Settings.AreDevToolsEnabled := Value
	}
	AreHostObjectsAllowed { ;Boolean => Determines whether host objects are accessible from the page in WebView
		get => this.Settings.AreHostObjectsAllowed
		set => this.Settings.AreHostObjectsAllowed := Value
	}
	HiddenPdfToolbarItems { ;Integer => Used to customize the PDF toolbar items
		/**
		 * None: 		 0
		 * Save: 		 1
		 * Print: 		 2
		 * SaveAs: 		 4
		 * ZoomIn: 		 8
		 * ZoomOut: 	 16
		 * Rotate: 		 32
		 * FitPage: 	 64
		 * PageLayout: 	 128
		 * Bookmarks: 	 256 ;This option is broken in the current runtime. See: https://github.com/MicrosoftEdge/WebView2Feedback/issues/2866
		 * PageSelector: 512
		 * Search: 		 1024
		 * FullScreen:   2048
		 * MoreSettings: 4096
		 * Add up numbers if you want to hide multiple items, Ex: 257 to hide Bookmarks and Save
		 **/
		get => this.Settings.HiddenPdfToolbarItems
		set => this.Settings.HiddenPdfToolbarItems := Value
	}
	IsBuiltInErrorPageEnabled { ;Boolean => Determines whether to disable built in error page for navigation failure and render process failure
		get => this.Settings.IsBuiltInErrorPageEnabled
		set => this.Settings.IsBuiltInErrorPageEnabled := Value
	}
	IsGeneralAutofillEnabled { ;Boolean => Determines whether general form information will be saved and autofilled
		get => this.Settings.IsGeneralAutofillEnabled
		set => this.Settings.IsGeneralAutofillEnabled := Value
	}
	IsNonClientRegionSupportEnabled { ;Boolean => The IsNonClientRegionSupportEnabled property enables web pages to use the app-region CSS style
		get => this.Settings.IsNonClientRegionSupportEnabled
		set => this.Settings.IsNonClientRegionSupportEnabled := Value
	}
	IsPasswordAutosaveEnabled { ;Boolean => Determines whether password information will be autosaved
		get => this.Settings.IsPasswordAutosaveEnabled
		set => this.Settings.IsPasswordAutosaveEnabled := Value
	}
	IsPinchZoomEnabled { ;Boolean => Determines the ability of the end users to use pinching motions on touch input enabled devices to scale the web content in the WebView2
		get => this.Settings.IsPinchZoomEnabled
		set => this.Settings.IsPinchZoomEnabled := Value
	}
	IsReputationCheckingRequired { ;Boolean => Determines whether SmartScreen is enabled when visiting web pages
		get => this.Settings.IsReputationCheckingRequired
		set => this.Settings.IsReputationCheckingRequired := Value
	}
	IsScriptEnabled { ;Boolean => Determines whether running JavaScript is enabled in all future navigations in the WebView
		get => this.Settings.IsScriptEnabled
		set => this.Settings.IsScriptEnabled := Value
	}
	IsStatusBarEnabled { ;Boolean => Determines whether the status bar is displayed
		get => this.Settings.IsStatusBarEnabled
		set => this.Settings.IsStatusBarEnabled := Value
	}
	IsSwipeNavigationEnabled { ;Boolean => Determines whether the end user to use swiping gesture on touch input enabled devices to navigate in WebView2
		get => this.Settings.IsSwipeNavigationEnabled
		set => this.Settings.IsSwipeNavigationEnabled := Value
	}
	IsWebMessageEnabled { ;Boolean => Determines whether communication from the host to the top-level HTML document of the WebView is allowed
		get => this.Settings.IsWebMessageEnabled
		set => this.Settings.IsWebMessageEnabled := Value
	}
	IsZoomControlEnabled { ;Boolean => Determines whether the user is able to impact the zoom of the WebView
		get => this.Settings.IsZoomControlEnabled
		set => this.Settings.IsZoomControlEnabled := Value
	}
	UserAgent { ;String => Determines WebView2's User Agent
		get => this.Settings.UserAgent
		set => this.Settings.UserAgent := Value
	}

	Source => this.wv.Source ;Returns Uri of current page
	Navigate(Uri) => this.wv.Navigate(Uri) ;Navigate to new Uri
	NavigateToString(HtmlContent) => this.wv.NavigateToString(HtmlContent) ;Navigate to text (essentially create a webpage from a string)
	AddScriptToExecuteOnDocumentCreatedAsync(JavaScript) => this.wv.AddScriptToExecuteOnDocumentCreatedAsync(JavaScript) ;Adds JavaScript to run when the DOM is created
	AddScriptToExecuteOnDocumentCreated(JavaScript) {
		AddScriptToExecuteOnDocumentCreatedPromise := this.wv.AddScriptToExecuteOnDocumentCreatedAsync(JavaScript)
		AddScriptToExecuteOnDocumentCreatedPromise.await2(WebViewToo.ScriptTimeoutMs)
		return Trim(AddScriptToExecuteOnDocumentCreatedPromise.Result, "`"")
	}
	RemoveScriptToExecuteOnDocumentCreated(Id) => this.wv.RemoveScriptToExecuteOnDocumentCreated(Id)
	ExecuteScriptAsync(JavaScript) => this.wv.ExecuteScriptAsync(JavaScript) ;Execute code on the current Webpage
	ExecuteScript(JavaScript) {
		ExecuteScriptPromise := this.wv.ExecuteScriptAsync(JavaScript)
		ExecuteScriptPromise.await2(WebViewToo.ScriptTimeoutMs)
		return Trim(ExecuteScriptPromise.Result, "`"")
	}
	CapturePreviewAsync(ImageFormat, ImageStream) => this.wv.CapturePreviewAsync(ImageFormat, ImageStream) ;Take a "screenshot" of the current WebView2 content
	CapturePreview(ImageFormat, ImageStream) {
		CapturePreviewPromise := this.wv.CapturePreviewAsync(ImageFormat, ImageStream)
		CapturePreviewPromise.await2()
		return CapturePreviewPromise.Result
	}
	Reload() => this.wv.Reload() ;Reloads the current page

	/**
	 * In order to use PostWebMessageAsJson() or PostWebMessageAsString(), you'll need to setup your webpage to listen to messages
	 * First, MyWindow.Settings.IsWebMessageEnabled must be set to true
	 * On your webpage itself, you'll need to setup an EventListner and Handler for the WebMessages
	 * 		window.chrome.webview.addEventListener('message', ahkWebMessage);
	 * 		function ahkWebMessage(Msg) {
	 * 			console.log(Msg);
	 * 		}
	 **/
	PostWebMessageAsJson(WebMessageAsJson) => this.wv.PostWebMessageAsJson(WebMessageAsJson) ;Posts the specified JSON message to the top level document in this WebView
	PostWebMessageAsString(WebMessageAsString) => this.wv.PostWebMessageAsString(WebMessageAsString) ;Posts the specified STRING message to the top level document in this WebView
	CallDevToolsProtocolMethodAsync(MethodName, ParametersAsJson) => this.wv.CallDevToolsProtocolMethodAsync(MethodName, ParametersAsJson) ;Runs an DevToolsProtocol method
	BrowserProcessId => this.wv.BrowserProcessId ;Returns the process ID of the browser process that hosts the WebView2
	CanGoBack => this.wv.CanGoBack ;Returns true if the WebView is able to navigate to a previous page in the navigation history
	CanGoForward => this.wv.CanGoForward ;Returns true if the WebView is able to navigate to a next page in the navigation history
	GoBack() => this.wv.GoBack() ;GoBack to the previous page in the navigation history
	GoForward() => this.wv.GoForward() ;GoForward to the next page in the navigation history
	GetDevToolsProtocolEventReceiver(EventName) => this.wv.GetDevToolsProtocolEventReceiver(EventName) ;Gets a DevTools Protocol event receiver that allows you to subscribe to a DevToolsProtocol event
	Stop() => this.wv.Stop() ;Stops all navigations and pending resource fetches
	DocumentTitle => this.wv.DocumentTitle ;Returns the DocumentTitle of the current webpage
	AddHostObjectToScript(ObjName, Obj) => this.wv.AddHostObjectToScript(ObjName, Obj) ;Create object link between the WebView2 and the AHK Script
	RemoveHostObjectFromScript(ObjName) => this.wv.RemoveHostObjectFromScript(ObjName) ;Delete object link from the WebView2
	OpenDevToolsWindow() => this.wv.OpenDevToolsWindow() ;Opens DevTools for the current WebView2
	ContainsFullScreenElement => this.wv.ContainsFullScreenElement ;Returns true if the WebView contains a fullscreen HTML element
	AddWebResourceRequestedFilter(Uri, ResourceContext) => this.wv.AddWebResourceRequestedFilter(Uri, ResourceContext) ;Adds a URI and resource context filter for the WebResourceRequested event
	RemoveWebResourceRequestedFilter(Uri, ResourceContext) => this.wv.RemoveWebResourceRequestedFilter(Uri, ResourceContext) ;Removes a matching WebResource filter that was previously added for the WebResourceRequested event
	NavigateWithWebResourceRequest(Request) => this.wv.NavigateWithWebResourceRequest(Request) ;Navigates using a constructed CoreWebView2WebResourceRequest object
	CookieManager => this.wv.CookieManager ;Gets the CoreWebView2CookieManager object associated with this CoreWebView2
	GetCookiesAsync(Uri) => this.CookieManager.GetCookies(Uri) ;Gets a list of cookies matching the specific URI

	Environment => this.wv.Environment ;Returns Map() of Environment settings
	CreateCoreWebView2ControllerAsync(ParentWindow) => this.Environment.CreateWebView2ControllerAsync(ParentWindow)
	CreateWebResourceResponse(Content, StatusCode, ReasonPhrase, Headers) => this.Environment.CreateWebResourceResponse(Content, StatusCode, ReasonPhrase, Headers)
	BrowserVersionString => this.Environment.BrowserVersionString ;Returns the browser version info of the current CoreWebView2Environment, including channel name if it is not the stable channel
	FailureReportFolderPath => this.Environment.FailureReportFolderPath ;Returns the failure report folder that all CoreWebView2s created from this environment are using
	UserDataFolder => this.Environment.UserDataFolder ;Returns the user data folder that all CoreWebView2s created from this environment are using
	CreateWebResourceRequest(Uri, Method, PostData, Headers) => this.Environment.CreateWebResourceRequest(Uri, Method, PostData, Headers) ;Creates a new CoreWebView2WebResourceRequest object
	CreateCoreWebView2CompositionControllerAsync(ParentWindow) => this.Environment.CreateCoreWebView2CompositionControllerAsync(ParentWindow) ;Creates a new WebView for use with visual hosting
	CreateCoreWebView2PointerInfo() => this.Environment.CreateCoreWebView2PointerInfo() ;Returns Map() of a combined win32 POINTER_INFO, POINTER_TOUCH_INFO, and POINTER_PEN_INFO object
	GetAutomationProviderForWindow(Hwnd) => this.Environment.GetAutomationProviderForWindow(Hwnd) ;PRODUCES ERROR, REACH OUT TO THQBY
	CreatePrintSettings() => this.Environment.CreatePrintSettings() ;Creates the CoreWebView2PrintSettings used by the PrintToPdfAsync(String, CoreWebView2PrintSettings) method
	GetProcessInfos() => this.Environment.GetProcessInfos() ;Returns the list of all CoreWebView2ProcessInfo using same user data folder except for crashpad process
	CreateContextMenuItem(Label, IconStream, Kind) => this.Environment.CreateContextMenuItem(Label, IconStream, Kind) ;PRODUCES ERROR, REACH OUT TO THQBY
	CreateCoreWebView2ControllerOptions() => this.Environment.CreateCoreWebView2ControllerOptions() ;PRODUCES ERROR, REACH OUT TO THQBY
	CreateCoreWebView2ControllerWithOptionsAsync(ParentWindow, Options) => this.Environment.CreateCoreWebView2ControllerWithOptionsAsync(ParentWindow, Options) ;PRODUCES ERROR, REACH OUT TO THQBY -- I think the issue is part of the `CreateCoreWEbView2ControllerOptions()` method
	CreateCoreWebView2CompositionControllerWithOptionsAsync(ParentWindow, Options) => this.Environment.CreateCoreWebView2CompositionControllerWithOptionsAsync(ParentWindow, Options) ;PRODUCES ERROR, REACH OUT TO THQBY -- I think the issue is part of the `CreateCoreWEbView2ControllerOptions()` method
	CreateSharedBuffer(Size) => this.Environment.CreateSharedBuffer(Size) ;Create a shared memory based buffer with the specified size in bytes -- PRODUCES ERROR, REACH OUT TO THQBY

	TrySuspendAsync() => this.wv.TrySuspendAsync() ;Must set `IsVisible := 0` before trying to call
	Resume() => this.wv.Resume() ;Resumes the WebView so that it resumes activities on the web page. Will fail unless you set `IsVisible := 1`
	IsSuspended => this.wv.IsSuspended ;Returns true if the WebView is suspended
	SetVirtualHostNameToFolderMapping(HostName, FolderPath, AccessKind) => this.wv.SetVirtualHostNameToFolderMapping(HostName, FolderPath, AccessKind) ;Sets a mapping between a virtual host name and a folder path to make available to web sites via that host name
	ClearVirtualHostNameToFolderMapping(HostName) => this.wv.ClearVirtualHostNameToFolderMapping(HostName) ;Clears a host name mapping for local folder that was added by SetVirtualHostNameToFolderMapping()
	OpenTaskManagerWindow() => this.wv.OpenTaskManagerWindow() ;Opens the Browser Task Manager view as a new window in the foreground
	IsMuted { ;Indicates whether all audio output from this CoreWebView2 is muted or not. Set to true will mute this CoreWebView2, and set to false will unmute this CoreWebView2. true if audio is muted
		get => this.wv.IsMuted
		set => this.wv.IsMuted := Value
	}
	IsDocumentPlayingAudio => this.wv.IsDocumentPlayingAudio ;Returns true if audio is playing even if IsMuted is true
	IsDefaultDownloadDialogOpen => this.wv.IsDefaultDownloadDialogOpen ;Returns true if the default download dialog is currently open
	OpenDefaultDownloadDialog() => this.wv.OpenDefaultDownloadDialog() ;Opens the DownloadDialog Popup Window
	CloseDefaultDownloadDialog() => this.wv.CloseDefaultDownloadDialog() ;Closes the DownloadDialog Popup Window
	DefaultDownloadDialogCornerAlignment { ;Position of DownloadDialog does not update until after the WebView2 position or size has changed
		get => this.wv.DefaultDownloadDialogCornerAlignment ;Return the current corner the DownloadDialog will show up in (0 := TopLeft, 1 := TopRight, 2 := BottomLeft, 3 := BottomRight)
		set => this.wv.DefaultDownloadDialogCornerAlignment := Value ;Set the corner of the WebView2 that the DownloadDialog will show up in (0 := TopLeft, 1 := TopRight, 2 := BottomLeft, 3 := BottomRight)
	}
	DefaultDownloadDialogMargin { ;Working, but I don't know how to accurately assign a new Margin yet. We can assign one via an Integer, but it's hit and miss to get the position correct
		get => this.wv.DefaultDownloadDialogMargin
		set => this.wv.DefaultDownloadDialogMargin := Value
	}
	CallDevToolsProtocolMethodForSessionAsync(SessionId, MethodName, ParametersAsJson) => this.wv.CallDevToolsProtocolMethodForSessionAsync(SessionId, MethodName, ParametersAsJson) ;Runs a DevToolsProtocol method for a specific session of an attached target
	StatusBarText => this.wv.StatusBarText ;Returns the current text of the WebView2 StatusBar
	Profile => this.wv.Profile ;Returns the associated CoreWebView2Profile object of CoreWebView2
	ClearServerCertificateErrorActionsAsync() => this.wv.ClearServerCertificateErrorActionsAsync()
	FaviconUri => this.wv.FaviconUri ;Returns the Uri as a string of the current Favicon. This will be an empty string if the page does not have a Favicon
	GetFaviconAsync(Format) => this.wv.GetFaviconAsync(Format) ;Get the downloaded Favicon image for the current page and copy it to the image stream
	PrintAsync(PrintSettings) => this.wv.PrintAsync(PrintSettings) ;Print the current web page asynchronously to the specified printer with the provided settings
	PrintToPdfAsync(ResultFilePath, PrintSettings) => this.wv.PrintToPdfAsync(ResultFilePath, PrintSettings) ;Print the current page to PDF with the provided settings
	ShowPrintUI(PrintDialogKind) => this.wv.ShowPrintUI(PrintDialogKind) ;Opens the print dialog to print the current web page. Browser printDialogKind := 0, System printDialogKind := 1
	PrintToPdfStreamAsync(PrintSettings) => this.wv.PrintToPdfStreamAsync(PrintSettings) ;Provides the PDF data of current web page for the provided settings to a Stream
	PostSharedBufferToScript(SharedBuffer, Access, AdditionalDataAsJson) => this.wv.PostSharedBufferToScript(SharedBuffer, Access, AdditionalDataAsJson) ;Share a shared buffer object with script of the main frame in the WebView
	MemoryUsageTargetLevel { ;0 = Normal, 1 = Low; Low can be used for apps that are inactive to conserve memory usage
		get => this.wv.MemoryUsageTargetLevel
		set => this.wv.MemoryUsageTargetLevel := Value
	}

	;-------------------------------------------------------------------------------------------
	;Handler Assignments
	static PlaceholderHandler(Handler, ICoreWebView2, Args) {
		;MsgBox(handler, "WebviewWindow.PlaceholderHandler()", "262144")
	}

	;Controller
	ZoomFactorChanged(Handler) => this.wvc.add_ZoomFactorChanged(Handler)
	MoveFocusRequested(Handler) => this.wvc.add_MoveFocusRequested(Handler)
	GotFocus(Handler) => this.wvc.add_GotFocus(Handler)
	LostFocus(Handler) => this.wvc.add_LostFocus(Handler)
	AcceleratorKeyPressed(Handler) => this.wvc.add_AcceleratorKeyPressed(Handler)
	RasterizationScaleChanged(Handler) => this.wvc.add_RasterizationScaleChanged(Handler)

	;Core
	NavigationStarting(Handler) => this.wv.add_NavigationStarting(Handler)
	ContentLoading(Handler) => this.wv.add_ContentLoading(Handler)
	SourceChanged(Handler) => this.wv.add_SourceChanged(Handler)
	HistoryChanged(Handler) => this.wv.add_HistoryChanged(Handler)
	NavigationCompleted(Handler) => this.wv.add_NavigationCompleted(Handler)
	ScriptDialogOpening(Handler) => this.wv.add_ScriptDialogOpening(Handler)
	PermissionRequested(Handler) => this.wv.add_PermissionRequested(Handler)
	ProcessFailed(Handler) => this.wv.add_ProcessFailed(Handler)
	WebMessageReceived(Handler) => this.wv.add_WebMessageReceived(Handler)
	NewWindowRequested(Handler) => this.wv.add_NewWindowRequested(Handler)
	DocumentTitleChanged(Handler) => this.wv.add_DocumentTitleChanged(Handler)
	ContainsFullScreenElementChanged(Handler) => this.wv.add_ContainsFullScreenElementChanged(Handler)
	WebResourceRequested(Handler) => this.wv.add_WebResourceRequested(Handler)
	WindowCloseRequested(Handler) => this.wv.add_WindowCloseRequested(Handler)
	WebResourceResponseReceived(Handler) => this.wv.add_WebResourceResponseReceived(Handler)
	DOMContentLoaded(Handler) => this.wv.add_DOMContentLoaded(Handler)
	FrameCreated(Handler) => this.wv.add_FrameCreated(Handler)
	DownloadStarting(Handler) => this.wv.add_ownloadStarting(Handler)
	ClientCertificateRequested(Handler) => this.wv.add_ClientCertificateRequested(Handler)
	IsMutedChanged(Handler) => this.wv.add_IsMutedChanged(Handler)
	IsDocumentPlayingAudioChanged(Handler) => this.wv.add_IsDocumentPlayingAudioChanged(Handler)
	IsDefaultDownloadDialogOpenChanged(Handler) => this.wv.add_IsDefaultDownloadDialogOpenChanged(Handler)
	BasicAuthenticationRequested(Handler) => this.wv.add_BasicAuthenticationRequested(Handler)
	ContextMenuRequested(Handler) => this.wv.add_ContextMenuRequested(Handler)
	StatusBarTextChanged(Handler) => this.wv.add_StatusBarTextChanged(Handler)
	ServerCertificateErrorDetected(Handler) => this.wv.add_ServerCertificateErrorDetected(Handler)
	FaviconChanged(Handler) => this.wv.add_FaviconChanged(Handler)
	LaunchingExternalUriScheme(Handler) => this.wv.add_LaunchingExternalUriScheme(Handler)

	/**
	 * The following event handlers are commented out for the time being.
	 * Their assignments are not accurate and cannot be used directly,
	 * I'm leaving them here for easy tracking of event handlers and
	 * I may revisit fixing them in the future.
	 **/
	/*
	;DownloadOperation
	BytesReceivedChanged(Handler) => this.BytesReceivedChangedHandler := this.do.BytesReceivedChanged(Handler)
	EstimatedEndTimeChanged(Handler) => this.EstimatedEndTimeChangedHandler := WebView2.Handler(Handler)
	StateChanged(Handler) => this.StateChangedHandler := WebView2.Handler(Handler)
	
	;Environment
	NewBrowserVersionAvailable(Handler) => this.NewBrowserVersionAvailableHandler := this.wv.NewBrowserVersionAvailable(Handler)
	BrowserProcessExited(Handler) => this.BrowserProcessExitedHandler := this.wv.BrowserProcessExited(Handler)
	ProcessInfosChanged(Handler) => this.ProcessInfosChangedHandler := this.wv.ProcessInfosChanged(Handler)
	
	;Frame
	FrameNameChanged(Handler) => this.FrameNameChangedHandler := this.wv.NameChanged(Handler)
	FrameDestroyed(Handler) => this.FrameDestroyedHandler := this.wv.FrameDestroyed(Handler)
	FrameNavigationStarting(Handler) => this.FrameNavigationStartingHandler := this.wv.FrameNavigationStarting(Handler)
	FrameNavigationCompleted(Handler) => this.FrameNavigationCompletedHandler := this.wv.FrameNavigationCompleted(Handler)
	FrameContentLoading(Handler) => this.FrameContentLoadingHandler := this.wv.FrameContentLoading(Handler)
	FrameDOMContentLoaded(Handler) => this.FrameDOMContentLoadedHandler := this.wv.FrameDOMContentLoaded(Handler)
	FrameWebMessageReceived(Handler) => this.FrameWebMessageReceivedHandler := this.wv.FrameWebMessageReceived(Handler)
	FramePermissionRequested(Handler) => this.FramePermissionRequestedHandler := this.wv.FramePermissionRequested(Handler)
	
	;Profile
	ClearBrowsingDataAll(Handler) => this.ClearBrowsingDataAllHandler := this.wv.ClearBrowsingDataAll(Handler)
	
	;CompositionController
	CursorChanged(Handler) => this.CursorChangedHandler := this.wv.CursorChanged(Handler)
	
	;ContextMenuItem
	CustomItemSelected(Handler) => this.CustomItemSelectedHandler := this.wv.CustomItemSelected(Handler)
	
	;DevToolsProtocolEventReceiver
	DevToolsProtocolEventReceived(Handler) => this.DevToolsProtocolEventReceivedHandler := this.wv.DevToolsProtocolEventReceived(Handler)
	
	;WebResourceResponseView
	GetContent(Handler) => this.GetContentHandler := this.wv.GetContent(Handler)
	*/
}
