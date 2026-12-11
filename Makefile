.PHONY: app run install stop test icon clean

app:            ## Build build/Snip.app
	Scripts/build-app.sh

stop:           ## Quit any running Snip (only one copy runs at a time)
	-pkill -x Snip && while pgrep -x Snip >/dev/null; do sleep 0.1; done

run: app stop   ## Build, then launch the build
	open build/Snip.app

install: app stop  ## Build, copy to /Applications, and launch
	rm -rf /Applications/Snip.app
	cp -R build/Snip.app /Applications/Snip.app
	open /Applications/Snip.app

test:           ## Run the tests (the plugin path is needed with Command Line Tools and no Xcode)
	swift test -Xswiftc -plugin-path -Xswiftc "$$(xcode-select -p)/usr/lib/swift/host/plugins/testing"

icon:           ## Regenerate Resources/AppIcon.icns
	swift Scripts/make-icon.swift Resources/AppIcon.icns

clean:
	rm -rf .build build
