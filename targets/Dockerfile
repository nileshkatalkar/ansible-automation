FROM ubuntu:24.04
RUN apt-get update \
    && apt-get install -y --no-install-recommends openssh-server python3 sudo curl \
    && mkdir -p /run/sshd /root/.ssh \
    && ssh-keygen -A \
    && rm -rf /var/lib/apt/lists/*
COPY keys/lab_key.pub /root/.ssh/authorized_keys
RUN chmod 700 /root/.ssh && chmod 600 /root/.ssh/authorized_keys
CMD ["/usr/sbin/sshd", "-D"]