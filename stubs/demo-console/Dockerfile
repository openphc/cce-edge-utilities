# demo-console: a runtime image around the boot jar, which the Gradle build makes first
# (./gradlew bootJar). Configured from the environment (deploy/demo/console/compose.yml).
FROM eclipse-temurin:21-jre-alpine

RUN apk add --no-cache wget

WORKDIR /app
COPY build/libs/demo-console.jar app.jar

# Run as the server's user (compose.yml sets it), so that it shares the demo-control folder.
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
    CMD ["/usr/bin/wget", "--no-verbose", "--tries=1", "--spider", "http://127.0.0.1:8080/actuator/health"]

ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar \"$@\"", "--"]
