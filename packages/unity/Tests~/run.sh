#!/bin/sh
cd "$(dirname "$0")" && exec dotnet run --project run/Tests.csproj
