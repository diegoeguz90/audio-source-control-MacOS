.PHONY: build run install debug clean

build:
	@chmod +x scripts/build_app.sh
	@./scripts/build_app.sh release

debug:
	@chmod +x scripts/build_app.sh
	@./scripts/build_app.sh debug

install: build
	@rm -rf /Applications/AudioSourceControl.app
	@cp -R build/AudioSourceControl.app /Applications/AudioSourceControl.app
	@echo "==> Instalado en /Applications/AudioSourceControl.app"

run: build
	@open build/AudioSourceControl.app

clean:
	@swift package clean
	@rm -rf build .build
