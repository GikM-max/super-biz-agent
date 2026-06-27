@echo off
chcp 65001 >nul               REM 将终端编码设置为 UTF-8 (65001)，防止中文日志和提示出现乱码
setlocal enabledelayedexpansion REM 开启变量延迟扩展，允许在 if/for 循环内部动态更新和读取变量（使用 !var!）

echo ====================================
echo 启动 SuperBizAgent 服务
echo ====================================
echo.

REM ----------------------------------------------------------------------------
REM [Step 1] 检查包管理器：优先使用新一代超快的 Python 包管理工具 uv
REM ----------------------------------------------------------------------------
echo [1/6] 检查包管理器...
where uv >nul 2>&1            REM 在系统环境变量中查找 uv 命令
if errorlevel 1 (
    echo [信息] uv 未安装，将使用传统 pip 方式
    echo [提示] 安装 uv 可提升速度：pip install uv
    set USE_UV=0
) else (
    echo [成功] 检测到 uv 包管理器
    set USE_UV=1
)
echo.

REM ----------------------------------------------------------------------------
REM [Step 2] 配置 Python 版本：确保运行环境符合 pyproject.toml 要求的 3.11+
REM ----------------------------------------------------------------------------
echo [2/6] pipes 配置 Python 版本...
if exist .python-version (    REM 如果存在 .python-version 文件（常用于 uv 或 pyenv）
    set /p PYTHON_VERSION=<.python-version REM 读取文件的第一行内容到变量
    echo [信息] 当前配置版本: !PYTHON_VERSION!
    
    REM 规避不兼容版本：检查是否写着 3.10（根据 pyproject.toml，该项目最低要求 3.11）
    echo !PYTHON_VERSION! | findstr /C:"3.10" >nul
    if not errorlevel 1 (
        echo [警告] Python 3.10 不兼容，自动更新到 3.13...
        echo 3.13> .python-version         REM 强制将其复写为 3.13
        echo [成功] 已更新到 Python 3.13
    )
) else (
    echo [信息] 创建 .python-version 文件...
    echo 3.13> .python-version             REM 默认设定推荐版本为 3.13
)
echo.

REM ----------------------------------------------------------------------------
REM [Step 3] 虚拟环境管理：创建虚拟环境并同步/安装所有依赖
REM ----------------------------------------------------------------------------
echo [3/6] 创建/同步虚拟环境...
if exist .venv\Scripts\python.exe (       REM 如果虚拟环境已经存在
    echo [信息] 虚拟环境已存在，检查更新...
    
    if "%USE_UV%"=="1" (                  REM 优先使用 uv 同步依赖
        uv sync 2>nul
        if errorlevel 1 (                  REM 如果 uv sync 意外失败
            echo [警告] uv sync 失败，使用 pip 更新...
            .venv\Scripts\python.exe -m pip install -e . -q REM -e 代表可编辑模式(Editable)，-q 代表静默输出
        ) else (
            echo [成功] 使用 uv 同步完成
        )
    ) else (
        echo [信息] 使用 pip 更新依赖...
        .venv\Scripts\python.exe -m pip install -e . -q
    )
) else (
    echo [信息] 创建新的虚拟环境...
    
    if "%USE_UV%"=="1" (                  REM 使用 uv 一键创建并同步
        echo [信息] 尝试使用 uv sync 创建...
        uv sync 2>nul
        if not errorlevel 1 (
            echo [成功] 使用 uv 创建完成
            goto :venv_created             REM 跳转到虚拟环境就绪标签
        )
        echo [警告] uv sync 失败，回退到传统方式...
    )
    
    REM 传统 Python venv 创建逻辑
    echo [信息] 使用 python -m venv 创建...
    python -m venv .venv
    if errorlevel 1 (
        echo [错误] 虚拟环境创建失败
        echo [提示] 请确保已安装 Python 3.11+
        pause
        exit /b 1
    )
    
    REM 升级 pip 并安装当前目录（.）下的项目依赖
    echo [信息] 安装项目依赖（这可能需要几分钟）...
    .venv\Scripts\python.exe -m pip install --upgrade pip -q
    .venv\Scripts\python.exe -m pip install -e . -q
    if errorlevel 1 (
        echo [错误] 依赖安装失败
        pause
        exit /b 1
    )
    echo [成功] 虚拟环境创建完成
)

:venv_created
echo [成功] 虚拟环境就绪
echo.

REM 定义后续执行 Python 脚本时使用的虚拟环境解释器绝对路径
set PYTHON_CMD=.venv\Scripts\python.exe

REM ----------------------------------------------------------------------------
REM [Step 4] 启动向量数据库：通过 Docker Compose 启动上一阶段配置的 Milvus 栈
REM ----------------------------------------------------------------------------
echo [4/6] 启动 Milvus 向量数据库...
docker ps --format "{{.Names}}" | findstr "milvus-standalone" >nul 2>&1 REM 检查容器是否已经跑着
if not errorlevel 1 (
    echo [信息] Milvus 容器已在运行
) else (
    REM 根据指定的编排文件（这里叫 vector-database.yml）在后台(-d)启动数据库集群
    docker compose -f vector-database.yml up -d
    if errorlevel 1 (
        echo [错误] Docker 启动失败，请确保 Docker Desktop 已启动
        pause
        exit /b 1
    )
    echo [信息] 等待 Milvus 启动（10秒）...
    timeout /t 10 /nobreak >nul            REM 强制等待 10 秒供数据库初始化
)
echo [成功] Milvus 数据库就绪
echo.

REM ----------------------------------------------------------------------------
REM [Step 5 & 6] 启动 MCP (模型上下文协议) 服务：智能体的外部工具/扩展接口
REM ----------------------------------------------------------------------------
echo [5/6] 启动 CLS MCP 服务...
REM 去掉 /min，让窗口可见以便排查启动错误
start "CLS MCP Server" %PYTHON_CMD% mcp_servers/cls_server.py
timeout /t 3 /nobreak >nul
echo [成功] CLS MCP 服务已启动
echo.

echo [6/6] 启动 Monitor MCP 服务...
start "Monitor MCP Server" %PYTHON_CMD% mcp_servers/monitor_server.py
timeout /t 3 /nobreak >nul
echo [成功] Monitor MCP 服务已启动
echo.

REM ----------------------------------------------------------------------------
REM [Step 7] 启动 FastAPI 核心业务服务
REM ----------------------------------------------------------------------------
echo [7/8] 启动 FastAPI 服务...
REM 启动 Uvicorn 服务器，绑定 9900 端口
start "SuperBizAgent API" %PYTHON_CMD% -m uvicorn app.main:app --host 0.0.0.0 --port 9900
echo [信息] 等待服务启动（15秒）...
timeout /t 15 /nobreak >nul                REM 给大模型框架和图结构加载留出 15 秒时间
echo.

REM ----------------------------------------------------------------------------
REM [Step 8] 服务状态自检与 RAG 知识库文档自动冷启动上传
REM ----------------------------------------------------------------------------
echo.
echo [信息] 检查服务状态...
curl -s http://localhost:9900/health >nul 2>&1 REM 静默请求健康检查接口
if errorlevel 1 (
    echo [警告] 服务可能还未完全启动，请稍等片刻
) else (
    echo [成功] FastAPI 服务运行正常
    echo.
    
    echo [8/8] 上传文档到向量数据库...
    REM 循环遍历本地 aiops-docs 文件夹下的所有 Markdown 运维手册
    for %%f in (aiops-docs\*.md) do (
        echo   上传: %%~nxf               REM 打印当前正在上传的文件名
        REM 模拟 Form 表单，将文件通过 POST 请求发送给 FastAPI 的知识库上传接口
        curl -s -X POST http://localhost:9900/api/upload -F "file=@%%f" >nul 2>&1
    )
    echo [成功] 文档上传完成
)

REM ==============================================================================
REM 启动结果控制台汇总聚合看板
REM ==============================================================================
echo.
echo ====================================
echo 服务启动完成！
echo ====================================
echo Web 界面: http://localhost:9900
echo API 文档: http://localhost:9900/docs
echo.
echo 查看日志:
echo   - FastAPI: logs\app_*.log（Loguru 日志，按天轮转）
echo   - CLS MCP: type mcp_cls.log
echo   - Monitor: type mcp_monitor.log
echo 停止服务: stop-windows.bat
echo ====================================
pause                                      REM 暂停，防止主批处理窗口直接关闭