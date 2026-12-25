SWIFT_JOBS ?= $(shell sysctl -n hw.logicalcpu)
APP = dist/AgentBuild Viewer.app
INSTALL_DIR ?= /Applications

# Wait for other builds on this Mac, and let them wait for this one.
REGISTRY = $(if $(AGENTLEASE_COMPILE_HOME),AGENTLEASE_HOME="$(AGENTLEASE_COMPILE_HOME)",-u AGENTLEASE_HOME)
COMPILE = env $(REGISTRY) agentlease run --resource host:compile --label 'Compile AgentBuildViewer' --
TEST = env $(REGISTRY) agentlease run --shared-resource host:test --label 'Test AgentBuildViewer' --

.PHONY: build test app run install

build:
	@$(COMPILE) swift build --jobs $(SWIFT_JOBS)

test:
	@$(COMPILE) swift build --build-tests --jobs $(SWIFT_JOBS)
	@$(TEST) swift test --skip-build $(if $(TEST_FILTER),--filter '$(TEST_FILTER)')

app:
	@$(COMPILE) swift build --configuration release --product AgentBuildViewer --jobs $(SWIFT_JOBS)
	@Scripts/make-app "$(APP)"

run: app
	@open "$(APP)"

install: app
	@Scripts/install-app "$(APP)" "$(INSTALL_DIR)"
