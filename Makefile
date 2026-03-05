APP_NAME = Default Input Device.app
BINARY_NAME = default-input-device

.PHONY: build app run install uninstall dmg clean

build:
	swift build -c release

app: build
	@echo "Creating app bundle..."
	@mkdir -p "$(APP_NAME)/Contents/MacOS"
	@cp .build/release/$(BINARY_NAME) "$(APP_NAME)/Contents/MacOS/$(BINARY_NAME)"
	@cp Info.plist "$(APP_NAME)/Contents/Info.plist"
	@echo "Created $(APP_NAME)"

run: build
	.build/release/$(BINARY_NAME)

install: app
	@echo "Installing $(APP_NAME) to /Applications..."
	@rm -rf "/Applications/$(APP_NAME)"
	@cp -R "$(APP_NAME)" "/Applications/$(APP_NAME)"
	@echo "Installed. Open 'Default Input Device' from Applications or Spotlight."

uninstall:
	@echo "Uninstalling..."
	@rm -rf "/Applications/$(APP_NAME)"
	@echo "Uninstalled. Config at ~/.config/default-input-device/ was kept."

dmg:
	./scripts/build-dmg.sh

clean:
	swift package clean
	rm -rf "$(APP_NAME)"
	rm -f DefaultInputDevice.dmg
