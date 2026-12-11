.PHONY: app run install stop test icon pictures clean

app:            ## Build build/SnipIt.app
	Scripts/build-app.sh

stop:           ## Quit any running SnipIt (only one copy runs at a time)
	-pkill -x SnipIt && while pgrep -x SnipIt >/dev/null; do sleep 0.1; done

run: app stop   ## Build, then launch the build
	open build/SnipIt.app

install: app stop  ## Build, copy to /Applications, and launch
	rm -rf /Applications/SnipIt.app
	cp -R build/SnipIt.app /Applications/SnipIt.app
	open /Applications/SnipIt.app

test:           ## Run the tests (the plugin path is needed with Command Line Tools and no Xcode)
	swift test -Xswiftc -plugin-path -Xswiftc "$$(xcode-select -p)/usr/lib/swift/host/plugins/testing"

icon:           ## Regenerate Resources/AppIcon.icns
	swift Scripts/make-icon.swift Resources/AppIcon.icns

pictures:       ## Regenerate the README's animations in docs/
	Scripts/make-pictures.sh

clean:
	rm -rf .build build
