#!/bin/bash
# Déploie le modèle décrit dans un profil (deploy/modele.env par défaut).
# Lancé par le pipeline ou à la main, depuis un dossier qui contient deploy/ et finetune/.
set -euo pipefail  # arrêter le script à la première erreur

source "${1:-deploy/modele.env}"  # charger le profil donné, sinon modele.env
LLM_DIR=${LLM_DIR:-/opt/llm}  # dossier de l'application sur l'instance
DEPOT=$(pwd)  # dossier depuis lequel le script est lancé
NOM="$MODEL_NOM:$MODEL_VERSION"  # nom complet, ex. eps-assistant:v1
FICHIER="$LLM_DIR/.modele-en-cours.gguf"  # fichier temporaire sur le disque
trap 'rm -f "$FICHIER"' EXIT  # supprimer le fichier temporaire à la fin, même en cas d'erreur

ollama() { (cd "$LLM_DIR" && docker compose exec -T ollama ollama "$@"); }  # raccourci vers Ollama dans le conteneur

echo "== Modèle demandé : $NOM"  # afficher le modèle voulu
if ollama list | grep -q "^$NOM "; then  # vérifier si le modèle est déjà installé
  echo "Déjà présent dans Ollama : rien à télécharger"  # aucun téléchargement nécessaire
else  # sinon, l'installer
  echo "== 1/3 Téléchargement depuis le registre : $MODEL_S3"  # annoncer le téléchargement
  aws s3 cp "$MODEL_S3" "$FICHIER" --no-progress  # télécharger le modèle depuis S3

  echo "== 2/3 Vérification de l'empreinte SHA-256"  # annoncer le contrôle
  if ! echo "$MODEL_SHA256  $FICHIER" | sha256sum -c -; then  # si l'empreinte ne correspond pas
    rm -f "$FICHIER"  # supprimer le mauvais fichier
    echo "Empreinte différente : fichier corrompu, ou MODEL_SHA256 faux. Déploiement annulé."  # expliquer l'erreur
    exit 1  # arrêter avec un échec
  fi  # fin du contrôle

  echo "== 3/3 Création dans Ollama"  # annoncer la création
  (  # début d'un bloc exécuté à part
    cd "$LLM_DIR"  # aller dans le dossier de l'application
    docker compose cp "$FICHIER" ollama:/tmp/modele.gguf  # copier le modèle dans le conteneur
    docker compose cp "$DEPOT/finetune/creer_modele.sh" ollama:/tmp/creer_modele.sh  # copier le script de création
    docker compose exec -T ollama sh /tmp/creer_modele.sh /tmp/modele.gguf "$NOM"  # créer le modèle
  )  # fin du bloc
  rm -f "$FICHIER"  # libérer l'espace disque
fi  # fin de l'installation

echo "== Bascule de l'application sur $NOM"  # annoncer le changement
case "$SYSTEM_PROMPT"
