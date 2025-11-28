# Self-Extracting Script Patterns

Common patterns and use cases for the self-extracting script skill.

## Basic Patterns

### Pattern 1: Simple Archive Extraction
Use when distributing compressed archives that just need to be extracted.

```bash
# User request: "Create a self-extractor for backup.tar.gz"
python scripts/create_self_extractor.py backup.tar.gz deploy_backup.sh
```

### Pattern 2: Auto-Executing Script
Use when the payload is an executable script that should run immediately.

```bash
# User request: "Create a self-extractor that runs setup.sh automatically"
python scripts/create_self_extractor.py setup.sh installer.sh --execute
```

### Pattern 3: Custom Output Name
Use when the extracted file should have a different name.

```bash
# User request: "Extract as 'prod_config.json' instead of the original name"
python scripts/create_self_extractor.py config.json deploy.sh --output prod_config.json
```

### Pattern 4: Python Script Auto-Execution
Use when embedding Python scripts that should run automatically.

```bash
# User request: "Create a self-extractor for my Python script"
python scripts/create_self_extractor.py data_processor.py run_processor.sh --execute
```

## Use Case Examples

### Use Case 1: Software Deployment
Package application files for deployment to systems without network access.

```bash
# Bundle application and dependencies
python scripts/create_self_extractor.py myapp.tar.gz deploy_myapp.sh \
    --description "MyApp v1.2.3 deployment package"
```

### Use Case 2: Configuration Distribution
Distribute configuration files to multiple servers.

```bash
# Embed configuration
python scripts/create_self_extractor.py server_config.yaml setup_server.sh \
    --output /etc/myapp/config.yaml
```

### Use Case 3: Automated Setup Scripts
Create installers that run setup logic immediately.

```bash
# Embed and auto-run setup script
python scripts/create_self_extractor.py install_deps.sh installer.sh \
    --execute \
    --description "Dependency installer for Project X"
```

### Use Case 4: Data Migration
Package data files for transfer and extraction.

```bash
# Embed database dump
python scripts/create_self_extractor.py database_dump.sql restore_db.sh \
    --description "Database backup from 2024-01-15"
```

## Binary vs Text Payloads

The script handles both binary and text files equally well:

- **Binary files**: Archives (.tar.gz, .zip), executables, images, databases
- **Text files**: Scripts (.sh, .py), configurations (.yaml, .json, .xml), documents

All payloads are base64-encoded, making them safe to embed in shell scripts.

## Size Considerations

Base64 encoding increases payload size by approximately 33%. For large files:

| Original | Encoded |
|----------|---------|
| 1 MB | ~1.33 MB |
| 10 MB | ~13.3 MB |
| 100 MB | ~133 MB |

For very large payloads (>50MB), consider alternative distribution methods like direct file transfer.
