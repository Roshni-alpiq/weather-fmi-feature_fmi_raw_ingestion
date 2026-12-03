FROM dataopslive/dataops-python3-runner:5-stable

# Below this point, all steps are setup for devcontainer
ARG SAML2AWS_VERSION='2.36.18'

RUN apt-get update && apt-get install -y groff && apt-get install -y vim
RUN curl -fsSL https://awscli.amazonaws.com/v2/install.sh | bash -s -- --system
RUN curl -L "https://github.com/Versent/saml2aws/releases/download/v${SAML2AWS_VERSION}/saml2aws_${SAML2AWS_VERSION}_linux_amd64.tar.gz" | tar -xz -C /bin && chmod u+x /bin/saml2aws
