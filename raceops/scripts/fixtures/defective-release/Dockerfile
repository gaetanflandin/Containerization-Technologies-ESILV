ARG HEALTHY_BASE
FROM ${HEALTHY_BASE}
LABEL org.opencontainers.image.title="RaceOps deliberately unhealthy demo fixture"
COPY fault.py /app/fault.py
CMD ["gunicorn", "--bind", "0.0.0.0:8000", "--workers", "2", "--access-logfile", "-", "fault:create_app()"]
