FROM node:22-alpine
WORKDIR /app
COPY server.js package.json ./
VOLUME /app/data
ENV DB_PATH=/app/data/wa.db
EXPOSE 8080
CMD ["node", "server.js"]
