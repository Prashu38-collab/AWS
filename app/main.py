import logging
import re
import uuid
from pathlib import Path

from fastapi import FastAPI, File, HTTPException, UploadFile
from fastapi.responses import FileResponse

from app.processor import process_csv
from app.schemas import UploadResponse

# Project directories
BASE_DIR = Path(__file__).resolve().parent.parent

UPLOAD_DIR = BASE_DIR / "uploads"
PROCESSED_DIR = BASE_DIR / "processed"


# Create directories if they don't exist
UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
PROCESSED_DIR.mkdir(parents=True, exist_ok=True)


# Maximum file size: 5 MB
MAX_FILE_SIZE = 5 * 1024 * 1024


# Logging configuration
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s - %(levelname)s - %(message)s"
)

logger = logging.getLogger("datadrop")


# FastAPI application
app = FastAPI(
    title="DataDrop API",
    description="CSV upload, validation and processing service",
    version="1.0.0"
)


# Home endpoint
@app.get("/")
def home():

    return {
        "message": "Welcome to DataDrop API",
        "version": "1.0.0"
    }


# Health endpoint
@app.get("/health")
def health():

    return {
        "status": "healthy",
        "service": "DataDrop API"
    }


# Upload and process CSV
@app.post("/upload", response_model=UploadResponse)
async def upload_csv(file: UploadFile = File(...)):

    # Validate filename
    if not file.filename or not file.filename.lower().endswith(".csv"):

        raise HTTPException(
            status_code=400,
            detail="Only CSV files are allowed."
        )

    # Read maximum 5 MB + 1 byte to detect oversized files
    content = await file.read(MAX_FILE_SIZE + 1)

    if not content:

        raise HTTPException(
            status_code=400,
            detail="Uploaded file is empty."
        )

    if len(content) > MAX_FILE_SIZE:

        raise HTTPException(
            status_code=413,
            detail="File exceeds the 5 MB limit."
        )

    # Generate unique ID
    file_id = str(uuid.uuid4())

    # Process CSV
    try:

        processed_content, total_rows, processed_rows = process_csv(
            content
        )

    except ValueError as error:

        raise HTTPException(
            status_code=400,
            detail=str(error)
        )

    # Store original and processed files
    original_path = UPLOAD_DIR / f"{file_id}.csv"

    processed_path = PROCESSED_DIR / f"{file_id}.csv"

    original_path.write_bytes(content)

    processed_path.write_bytes(processed_content)

    removed_rows = total_rows - processed_rows

    # Log processing details
    logger.info(
        "File processed: %s | Total: %s | Processed: %s",
        file_id,
        total_rows,
        processed_rows
    )

    return UploadResponse(
        file_id=file_id,
        original_filename=Path(file.filename).name,
        total_rows=total_rows,
        processed_rows=processed_rows,
        removed_rows=removed_rows,
        message="CSV uploaded and processed successfully."
    )


# Download processed CSV
@app.get("/files/{file_id}")
def download_processed_csv(file_id: str):

    # Validate file ID
    if not re.fullmatch(r"[0-9a-fA-F-]{36}", file_id):

        raise HTTPException(
            status_code=400,
            detail="Invalid file ID."
        )

    file_path = PROCESSED_DIR / f"{file_id}.csv"

    if not file_path.is_file():

        raise HTTPException(
            status_code=404,
            detail="Processed file not found."
        )

    return FileResponse(
        path=file_path,
        filename="cleaned_data.csv",
        media_type="text/csv"
    )
