# Spring PetClinic: https://github.com/spring-projects/spring-petclinic (Apache-2.0).
# Keep the builder base, sources and Maven command equivalent to the baseline.
FROM maven:3.9.16-eclipse-temurin-17@sha256:1a352420f7aba21f5ad08df31bab55f74c013fb491f1ae8ab1dd7ff9ed698584 AS builder

WORKDIR /app

COPY pom.xml LICENSE.txt README.md ./
COPY src ./src

# Temporary lab decision: compile tests, but skip ALL test execution, including
# integration tests that could start Docker Compose / Testcontainers containers.
RUN mvn --batch-mode --no-transfer-progress -DskipTests clean package

FROM eclipse-temurin:17-jre-alpine@sha256:2b4113ae80e31f103b284dd3bc3e008add670cf8555417b5b289fa1128f2f0a3 AS runtime

LABEL org.opencontainers.image.title="Spring PetClinic - multi-stage runtime" \
      org.opencontainers.image.source="https://github.com/spring-projects/spring-petclinic" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.revision="3be767b4d6ebde5e331302c546d31a3e6884737c"

WORKDIR /app

# Only the executable application artifact crosses from the builder stage.
COPY --from=builder /app/target/spring-petclinic-4.0.0-SNAPSHOT.jar /app/petclinic.jar
# Preserve the original legal notice, not build tools or application sources.
COPY LICENSE.txt /app/LICENSE.txt

ENV SERVER_PORT=8080 \
    SPRING_DOCKER_COMPOSE_ENABLED=false

EXPOSE 8080
USER 10001:10001

ENTRYPOINT ["java", "-jar", "/app/petclinic.jar"]
CMD ["--spring.output.ansi.enabled=never"]
