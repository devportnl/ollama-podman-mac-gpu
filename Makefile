# ============================================================================
# AI Stack Makefile - Apple Silicon M3 GPU (Podman Compose Edition)
# ============================================================================

# Systeembronnen voor de stabiele Apple VM
CPUS = 6
MEMORY = 20480
DISK_SIZE = 70
IMAGE_NAME = ollama-mac-gpu

.PHONY: init build start up stop down status clean Help

help: ## Toon deze help-functionaliteit
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-15s\033[0m %s\n", $$1, $$2}'

init: ## Initialiseer de Podman VM via Apple Hypervisor (libkrun)
	@echo "Initialiseren van Podman machine met libkrun provider..."
	podman machine init --provider libkrun --cpus $(CPUS) --memory $(MEMORY) --disk-size $(DISK_SIZE)

build: ## Bouw de custom GPU Ollama image met Mesa Krunkit & Vulkan drivers
	@echo "Bouwen van de custom GPU-enabled Ollama image voor Apple Silicon..."
	podman build -f ai-engine/Dockerfile -t $(IMAGE_NAME):latest ai-engine

start: ## Start de Podman VM (Zonder containers direct op te spinnen)
	@echo "Starten van Podman machine..."
	-podman machine start

up: ## Lanceer de complete AI stack (Ollama + Open WebUI) via Compose
	@echo "Starten van de AI-omgeving via Podman Compose..."
	podman compose -f podman-compose.yml up -d
	@echo "Succes! Open WebUI is bereikbaar op http://localhost:3000"

stop: ## Breek de stack af en zet de VM uit (voor accubesparing op je Mac)
	@echo "Afbreken van de AI netwerkomgeving..."
	-podman compose -f podman-compose.yml down
	@echo "Stoppen van Podman machine..."
	-podman machine stop

down: ## Stop de actieve containers zonder netwerken of data te wissen
	@echo "Stoppen van AI containers..."
	podman compose -f podman-compose.yml stop

status: ## Bekijk de status van de machine, pods en actieve containers
	@echo "=== PODMAN MACHINE STATUS ==="
	@podman machine list
	@echo "\n=== ACTIEVE AI CONTAINERS ==="
	@podman compose -f podman-compose.yml ps

clean: ## Volledige harde reset: Verwijdert alle images, containers en de VM
	@echo "⚠️ WAARSCHUWING: Dit wist alle opgeslagen modellen, chats en de VM!"
	-podman compose down -v --rmi all
	-podman system prune --all --force --volumes
	-podman machine rm --force podman-machine-default
