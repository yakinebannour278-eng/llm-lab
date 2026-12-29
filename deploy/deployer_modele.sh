#!/bin/bash
# Déploie le modèle décrit dans un profil (deploy/modele.env par défaut)
set -euo pipefail  # arrêter à la première erreur

source "${1:-deploy/modele.env}"  # charger le profil donné, sinon modele.env
LLM_DIR=${LLM_DIR:-/opt/llm}  # dossier de l'application
DEPOT=$(pwd)  # dossier du dépôt
NOM="$MODEL_NOM:$MODEL_VERSION"  # nom complet du modèle
FICHIER="$LLM_DIR/.modele-en-cours.gguf"  # fichier temporaire
trap 'rm -f "$FICHIER"' EXIT  # le supprimer à la fin

ollama() { (cd "$LLM_DIR" && docker compose exec -T ollama ollama "$@"); }  # raccourci vers Ollama

echo "== Modèle demandé : $NOM"  # afficher le modèle voulu
if ollama list | grep -q "^$NOM "; then  # déjà installé ?
  echo "Déjà présent dans Ollama : rien à télécharger"  # ne rien télécharger
else  # sinon, l'installer
  echo "== 1/3 Téléchargement depuis le registre : $MODEL_S3"  # annonce
  aws s3 cp "$MODEL_S3" "$FICHIER" --no-progress  # télécharger depuis S3
  echo "== 2/3 Vérification de l'empreinte SHA-256"  # annonce
  echo "$MODEL_SHA256  $FICHIER" | sha256sum -c -  # arrête le script si l'empreinte est fausse
  echo "== 3/3 Création dans Ollama"  # annonce
  cd "$LLM_DIR"  # aller dans le dossier de l'application
  docker compose cp "$FICHIER" ollama:/tmp/modele.gguf  # copier le modèle dans le conteneur
  docker compose cp "$DEPOT/finetune/creer_modele.sh" ollama:/tmp/creer_modele.sh  # copier le script
  docker compose exec -T ollama sh /tmp/creer_modele.sh /tmp/modele.gguf "$NOM"  # créer le modèle
  cd "$DEPOT"  # revenir au dépôt
fi  # fin de l'installation

echo "== Bascule de l'application sur $NOM"  # annonce
sed -i "s|^MODEL=.*|MODEL=$NOM|" "$LLM_DIR/.env"  # changer le modèle
sed -i '/^SYSTEM_PROMPT=/d' "$LLM_DIR/.env"  # retirer l'ancienne consigne
printf 'SYSTEM_PROMPT="%s"\n' "$SYSTEM_PROMPT" >> "$LLM_DIR/.env"  # écrire la nouvelle
echo "== Terminé"  # fin du script
