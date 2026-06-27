"""Day 3 动手练习：FastAPI + Pydantic 最简实践"""

from fastapi import FastAPI, APIRouter
from pydantic import BaseModel, Field


# ====== 1. 定义请求模型（前端传什么字段） ======
class HelloRequest(BaseModel):
    name: str = Field(default="World", description="你的名字")
    lang: str = Field(default="zh", description="语言：zh 或 en")


# ====== 2. 定义响应模型（后端返回什么字段） ======
class HelloResponse(BaseModel):
    greeting: str
    language: str


# ====== 3. 定义路由 ======
router = APIRouter()


@router.post("/hello", response_model=HelloResponse)
async def hello(req: HelloRequest):
    """一个简单的 Hello 接口"""
    if req.lang == "en":
        greeting = f"Hello, {req.name}!"
    else:
        greeting = f"你好，{req.name}！"
    return HelloResponse(greeting=greeting, language=req.lang)


@router.get("/hello/{name}")
async def hello_path(name: str):
    """路径参数练习：GET /hello/小明"""
    return {"greeting": f"你好，{name}！"}


# ====== 4. 创建 App 并挂载路由 ======
app = FastAPI(title="Day3 练习")
app.include_router(router, prefix="/api")


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8002)
