#!/bin/bash

set -e

_GREEN='\033[92m'
_GREEN='\033[92m'
_RED='\033[91m'
_GRAY='\033[90m'
_TEAL='\033[38;5;111m'
_ENDC='\033[0m'

# Only allowed values are "https" and "ssh"
if [ -z "${DEVCONTAINER_GIT_AUTH_METHOD:-}" ]; then
    export DEVCONTAINER_GIT_AUTH_METHOD="https"
fi

# ######################################
# # Cloning .localdev files            #
# ######################################

TMP_LOCATION=/tmp/alpiq-reference-project
if [ -z "${DEVCONTAINER_REF_PROJECT_BRANCH_NAME:-}" ]; then
    export DEVCONTAINER_REF_PROJECT_BRANCH_NAME="main"
fi

if [ -e "${CI_PROJECT_DIR}/.localdev" ]; then
    printf "${_GRAY}Folder .localdev already is cloned. Skipping..${_ENDC}\n" &&
    . ${CI_PROJECT_DIR}/.localdev/devcontainer/initialize.sh
    return 0
fi

if [ "${DEVCONTAINER_GIT_AUTH_METHOD}" = "https" ]; then
    printf "${_TEAL}HTTPS${_ENDC} ${_GRAY}| Cloning .localdev from alpiq-reference-project|${DEVCONTAINER_REF_PROJECT_BRANCH_NAME}${_ENDC}\n" &&
    git clone -q -b "${DEVCONTAINER_REF_PROJECT_BRANCH_NAME}" https://app.dataops.live/alpiq/reference-and-templates/alpiq-reference-project.git "${TMP_LOCATION}" &&
    mv "${TMP_LOCATION}/.localdev" "${CI_PROJECT_DIR}" &&
    rm -rf "${TMP_LOCATION}" &&
    . ${CI_PROJECT_DIR}/.localdev/devcontainer/initialize.sh
    return 0
fi


# ######################################
# # SSH Key Setup.                     #
# ######################################

if [ -z "${SSH_KEY_FILE_NAME}" ]; then
    SSH_KEY_FILE_NAME=$(ls ~/.ssh | grep -i 'alpiq' | grep -m 1 -vE '\.pub');
fi

if [ -z "${SSH_KEY_FILE_NAME}" ]; then
    SSH_KEY_FILE_NAME=$(ls ~/.ssh | grep -iE 'id_?(RSA|DSA|ECDSA|EdDSA|ED).*' | grep -m 1 -vE '\.pub')
fi

if [ -z "${SSH_KEY_FILE_NAME}" ]; then
    printf "${_RED}Please specify name of SSH_KEY_FILE_NAME variable. This variable should contain name of .ssh key used to connect to your DataOps.Live profile. Exiting...${_ENDC}\n" && return 1;
fi

git config --global core.sshCommand "ssh -F /dev/null -o StrictHostKeyChecking=accept-new" &&
ssh-keyscan app.dataops.live >> ~/.ssh/known_hosts 2>/dev/null &&
ssh-add ~/.ssh/${SSH_KEY_FILE_NAME} ||
(printf "${_RED}SSH agent failed to load SSH key ~/.ssh/${SSH_KEY_FILE_NAME}. Exiting...${_ENDC}\n" && return 1) &&
printf "${_TEAL}SSH${_ENDC} ${_GRAY}| Cloning .localdev from alpiq-reference-project|${DEVCONTAINER_REF_PROJECT_BRANCH_NAME}${_ENDC}\n" &&
git clone -q -b "${DEVCONTAINER_REF_PROJECT_BRANCH_NAME}" git@app.dataops.live:alpiq/reference-and-templates/alpiq-reference-project.git ${TMP_LOCATION} &&
printf "${_GREEN}Cloning .localdev files is finished successfully!${_ENDC}\n" ||
(printf "${_RED}Cloning .localdev files is finished failed. Exiting...${_ENDC}\n" && return 1) &&
mv "${TMP_LOCATION}/.localdev" "${CI_PROJECT_DIR}" &&
rm -rf "${TMP_LOCATION}" &&
. ${CI_PROJECT_DIR}/.localdev/devcontainer/initialize.sh

# Terminal: Create New Integrated Terminal (Local)
