"""Verify that the built app restricts Accessibility to template target verification."""
from pathlib import Path
import subprocess,sys
root=Path(__file__).resolve().parents[1]
texts='\n'.join(p.read_text() for p in (root/'Sources').glob('*.swift'))
for forbidden in ['CiscoObserver','CiscoConnectionClient','VPNCredentialStore','VPNSettingsController','SecItemCopyMatching','SecItemAdd','SecItemUpdate','SecItemDelete','AXUIElementPerformAction','AXUIElementSetAttributeValue','"connect"','"disconnect"']:
 assert forbidden not in texts,forbidden
app=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else root/'build/NoSleep.app'
symbols=subprocess.check_output(['nm','-u',str(app/'Contents/MacOS/NoSleep')],text=True)
for forbidden in ['_SecItem','_SCNetwork','_nw_path_monitor']:
 assert forbidden not in symbols,forbidden
imported = {line.split()[-1] for line in symbols.splitlines() if line.split()}
allowed_ax = {
 '_AXIsProcessTrusted', '_AXIsProcessTrustedWithOptions', '_AXUIElementCreateApplication',
 '_AXUIElementSetMessagingTimeout', '_AXUIElementGetTypeID', '_AXUIElementCopyAttributeValue',
 '_AXUIElementIsAttributeSettable', '_AXValueGetTypeID', '_AXValueGetValue',
 '_AXValueCreate', '_AXUIElementCopyParameterizedAttributeValue',
}
allowed_events = {
 '_CGEventCreateKeyboardEvent', '_CGEventSetFlags', '_CGEventPostToPid',
 '_CGEventGetFlags', '_CGEventGetType', '_CGEventGetIntegerValueField',
}
assert {name for name in imported if name.startswith('_AX')} <= allowed_ax, 'unexpected Accessibility API'
assert {name for name in imported if name.startswith('_CGEvent')} <= allowed_events, 'unexpected input event API'
print('PASS: built app has no Cisco, credentials or VPN commands; Accessibility is read-only and paste events are process-targeted')
