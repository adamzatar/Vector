
# Vector2FA Operations (Dev)

## Local Postgres (Docker)

Start Postgres 16 for development (app runs on host):

    docker compose -f deploy/docker/docker-compose.dev.yml up -d

## Migrate (dev DB)

    Scripts/migrate.sh

## Seed (dev DB)

    Scripts/seed.sh

## Reset (destructive!)

    docker compose -f deploy/docker/docker-compose.dev.yml down
    docker volume rm pgdata_dev   # WARNING: deletes all dev data
