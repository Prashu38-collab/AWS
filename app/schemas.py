from pydantic import BaseModel


class UploadResponse(BaseModel):
    file_id: str
    original_filename: str
    total_rows: int
    processed_rows: int
    removed_rows: int
    message: str
