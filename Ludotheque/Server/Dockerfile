FROM python:3.12-alpine
WORKDIR /app
COPY ludotheque_server.py /app/ludotheque_server.py
ENV LUDOTHEQUE_ROOT=/jeux \
    LUDOTHEQUE_PORT=8765 \
    PYTHONUNBUFFERED=1
EXPOSE 8765
VOLUME ["/jeux"]
CMD ["python", "/app/ludotheque_server.py"]
