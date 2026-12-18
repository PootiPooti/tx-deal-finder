# tx-deal-finder

![PowerShell 7](https://img.shields.io/badge/PowerShell-7.0+-5391FE?logo=powershell&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-Automated-2088FF?logo=githubactions&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)

An automated, serverless real estate and land deal-finder built with **PowerShell 7** and **GitHub Actions**. It continuously monitors Texas land listings, filters out high-risk flood zones, calculates rush-hour commute times to multiple target hubs, triages viable properties with **Gemini**, and pushes high-signal alerts (including price drops) to **Discord**.

---

## Why I Built This

This project came out of real-world necessity. Searching for land under strict household budget, location, and commute constraints meant manually cross-referencing Zillow listings, FEMA flood maps, and rush-hour traffic every day—only to miss good lots or waste time on flood-prone parcels.

Instead of doing that manually, I built a zero-infrastructure pipeline that runs on a daily schedule, remembers what it has already seen, detects seller price cuts, and only pings me when a listing actually fits our criteria.

---

## Architecture

```mermaid
flowchart LR
    A[GitHub Actions<br/>Daily Cron] --> B[Apify Zillow Scraper]
    B --> C{Seen Cache &<br/>Price-Drop Check}
    C -- Unchanged --> D[Skip]
    C -- New / Price Drop --> E[FEMA NFHL API<br/>Zone X + Retry/Backoff]
    E -- Non-Zone X --> D
    E -- Zone X --> F[Google Maps Routes API<br/>5 PM Rush-Hour Commutes]
    F --> G[Gemini AI Triage<br/>1-10 Deal Score]
    G -- Score >= 7 --> H[Discord Webhook Alert]
    G --> I[Save ID-to-Price Map<br/>actions/cache@v4]
