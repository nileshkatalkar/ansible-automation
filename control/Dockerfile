FROM python:3.12
RUN pip install --no-cache-dir ansible==10.5.0

RUN update-ca-certificates \
    && sed -i 's|http://|https://|g' /etc/apt/sources.list.d/*.sources
WORKDIR /work