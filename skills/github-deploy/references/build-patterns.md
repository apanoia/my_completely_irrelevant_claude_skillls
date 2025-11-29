# Build Patterns Reference

Common project types and their build/start patterns for Claude to recognize.

## Detection Matrix

| File Present | Language/Framework | Build Commands | Start Command |
|--------------|-------------------|----------------|---------------|
| `package.json` | Node.js | `npm install` | `npm start` or `node <main>` |
| `package-lock.json` | Node.js (npm) | `npm ci` | `npm start` |
| `yarn.lock` | Node.js (yarn) | `yarn install` | `yarn start` |
| `pnpm-lock.yaml` | Node.js (pnpm) | `pnpm install` | `pnpm start` |
| `requirements.txt` | Python | `pip install -r requirements.txt` | `python main.py` or `python app.py` |
| `pyproject.toml` | Python (modern) | `pip install .` | Check `[project.scripts]` |
| `setup.py` | Python (legacy) | `pip install .` | Check entry points |
| `Pipfile` | Python (pipenv) | `pipenv install` | `pipenv run python main.py` |
| `poetry.lock` | Python (poetry) | `poetry install` | `poetry run python main.py` |
| `Cargo.toml` | Rust | `cargo build --release` | `./target/release/<name>` |
| `go.mod` | Go | `go build` | `./<binary>` |
| `Makefile` | Various | `make` or `make build` | `make run` |
| `CMakeLists.txt` | C/C++ | `cmake . && make` | `./<binary>` |
| `Gemfile` | Ruby | `bundle install` | `ruby app.rb` or `rails server` |
| `mix.exs` | Elixir | `mix deps.get && mix compile` | `mix run` or `mix phx.server` |
| `build.gradle` | Java/Kotlin | `./gradlew build` | `java -jar build/libs/*.jar` |
| `pom.xml` | Java (Maven) | `mvn package` | `java -jar target/*.jar` |
| `composer.json` | PHP | `composer install` | `php artisan serve` (Laravel) |

## Docker Detection

| File Present | Build Command | Start Command |
|--------------|---------------|---------------|
| `docker-compose.yml` | `docker-compose build` | `docker-compose up -d` |
| `docker-compose.yaml` | `docker-compose build` | `docker-compose up -d` |
| `Dockerfile` | `docker build -t app .` | `docker run -d app` |

**Prefer docker-compose if present** - it handles networking, volumes, and multi-container setups.

## README Patterns to Look For

### Section Headers (case-insensitive)

```
## Installation
## Setup
## Getting Started
## Quick Start
## Building
## Build
## Development
## Running
## Usage
## Deploy
## Deployment
```

### Command Indicators

Look for code blocks after these patterns:
- "Run the following"
- "Execute"
- "Install dependencies"
- "To build"
- "To start"
- "To run"

### Common Start Commands in READMEs

```bash
# Node.js
npm start
npm run dev
npm run serve
node index.js
node server.js
node app.js

# Python
python main.py
python app.py
python -m flask run
python manage.py runserver
uvicorn main:app
gunicorn app:app

# Ruby
ruby app.rb
rails server
bundle exec rails s

# Go
go run main.go
./main

# Rust
cargo run
./target/release/<name>

# Java
java -jar app.jar
./mvnw spring-boot:run
./gradlew bootRun

# PHP
php artisan serve
php -S localhost:8000
```

## Environment Variables

### Common Patterns

```
PORT=3000
HOST=0.0.0.0
NODE_ENV=production
FLASK_ENV=production
RAILS_ENV=production
DATABASE_URL=...
REDIS_URL=...
SECRET_KEY=...
API_KEY=...
```

### Detection in README

Look for:
- `.env.example` file mentioned
- "Environment variables" section
- "Configuration" section
- Tables listing env vars

## Pre-Start Requirements

### System Dependencies

Some projects need system packages:

```bash
# Node.js native modules
apt-get install -y build-essential python3

# Image processing
apt-get install -y libvips-dev

# Database clients
apt-get install -y postgresql-client mysql-client

# Python scientific
apt-get install -y python3-dev libffi-dev
```

### Database Migrations

Look for migration commands:

```bash
# Node.js (various ORMs)
npm run migrate
npx prisma migrate deploy
npx sequelize db:migrate

# Python (Django)
python manage.py migrate

# Python (Alembic)
alembic upgrade head

# Ruby (Rails)
rails db:migrate

# Elixir (Ecto)
mix ecto.migrate
```

## Health Check Patterns

### Common Endpoints

```
/health
/healthz
/ping
/status
/api/health
/ready
/live
```

### Verification Commands

```bash
# HTTP check
curl -f http://localhost:PORT/health

# Process check
pgrep -f "node server.js"
pgrep -f "python main.py"

# Port check
nc -z localhost PORT
ss -tlnp | grep PORT
```

## Process Management

### Background Execution

```bash
# Simple background
nohup <command> > app.log 2>&1 &

# With process file
nohup <command> > app.log 2>&1 & echo $! > app.pid

# Disown to survive SSH disconnect
<command> & disown
```

### Stopping Previous Instance

```bash
# By PID file
[ -f app.pid ] && kill $(cat app.pid) 2>/dev/null

# By process name
pkill -f "node server.js"
pkill -f "python main.py"

# By port
fuser -k 3000/tcp
```
