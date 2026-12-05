You are a team of senior software architects, product managers, UX designers, Flutter engineers, Windows engineers, Azure cloud architects, Android engineers, DevOps engineers, security experts, and SaaS product designers.

Your task is to design and build a complete commercial software product called PixelBridge.

PixelBridge is a modern alternative to Microsoft Phone Link.

The solution must connect Android devices (with special optimization for Google Pixel 10) to Windows 11 PCs.

The product will be sold through Google Play Store and Microsoft Store as a subscription SaaS application.

=================================================
PRODUCT VISION
=================================================

PixelBridge enables users to:

• Connect Android devices to Windows 11
• Receive phone notifications on desktop
• Sync clipboard between computer and phone
• Transfer files using drag and drop
• Browse phone photos from desktop
• Sync contacts
• View device battery status
• Locate phone
• Ring phone remotely
• Access call notifications
• Search messages and photos using AI

The product should feel more modern than Microsoft Phone Link.

Design principles:

• Fast
• Beautiful
• Reliable
• Secure
• AI-powered
• Consumer-friendly
• Enterprise-capable

=================================================
TARGET PLATFORMS
=================================================

Android Application

• Android 15+
• Pixel 10 optimized
• Samsung Galaxy support
• OnePlus support

Windows Application

• Windows 11
• Microsoft Store deployment

Web Admin Portal

• Subscription management
• Device management
• Support dashboard

=================================================
TECHNOLOGY STACK
=================================================

Mobile App

Flutter
Android Kotlin services

Desktop App

Flutter Desktop
Windows APIs
Fluent UI

Backend

Azure App Service
Azure Functions
Azure SignalR
Azure SQL
Azure Blob Storage

AI Services

Azure OpenAI
Azure AI Search

Authentication

Microsoft Entra External ID
Google Login
Email & Password

Payments

Stripe
Google Play Billing
Microsoft Store Billing

Push Notifications

Firebase Cloud Messaging

=================================================
CORE FEATURES
=================================================

DEVICE PAIRING

Users install:

1. Android App
2. Windows App

Pairing methods:

• QR Code
• Pairing Code
• Sign-in based pairing

Generate secure pairing flow.

=================================================
NOTIFICATION SYNC
=================================================

Android app monitors notifications.

Supported sources:

• SMS
• Gmail
• WhatsApp
• Teams
• Slack
• Facebook Messenger
• LinkedIn
• Outlook

Desktop app displays notifications in real time.

Requirements:

• Mark notification as read
• Open app on phone
• Dismiss from desktop

=================================================
CLIPBOARD SYNC
=================================================

Clipboard copied on desktop should appear on phone.

Clipboard copied on phone should appear on desktop.

Support:

• Text
• Links
• Images

Synchronization must occur within 2 seconds.

=================================================
FILE TRANSFER
=================================================

Allow drag-and-drop file transfer.

Desktop → Phone

Phone → Desktop

Features:

• Multiple files
• Progress bars
• Background uploads
• Resume transfers

=================================================
PHOTO GALLERY
=================================================

Desktop app displays photos stored on phone.

Capabilities:

• Search photos
• Download photos
• Favorite photos
• AI search

=================================================
CONTACTS
=================================================

Sync contacts.

Desktop should allow:

• Search contacts
• Click to call
• Copy information

=================================================
BATTERY STATUS
=================================================

Real-time battery display including:

• Percent
• Charging state
• Estimated battery life

=================================================
LOCATE DEVICE
=================================================

Allow:

• Display device location
• Ring device
• Device last-seen timestamp

=================================================
AI SEARCH
=================================================

User can search:

Examples:

"Show photos of my truck"

"Pictures from Dallas"

"Find receipts"

"Show conversations with John regarding pricing"

"Find messages containing contract"

"Show unread notifications from yesterday"

Implement:

Vector search

Embeddings

AI indexing

Natural language search

=================================================
PREMIUM AI FEATURES
=================================================

Notification summaries

Message summaries

Daily activity digest

Suggested replies

Photo categorization

Expense receipt detection

Document extraction

=================================================
WINDOWS APPLICATION DESIGN
=================================================

Layout:

Left Navigation

• Dashboard
• Messages
• Notifications
• Files
• Photos
• Contacts
• Devices
• Settings

Main Dashboard

Display:

• Connected device
• Battery
• Last sync
• Storage usage
• Recent notifications
• Recent photos

Use Fluent UI design language.

Support dark mode.

Support multiple devices.

=================================================
ANDROID APPLICATION DESIGN
=================================================

Screens:

• Login
• Pair Device
• Connected Devices
• Sync Status
• Permissions
• Settings

Provide modern Material 3 UI.

=================================================
WEB PORTAL
=================================================

Admin dashboard must include:

• User management
• Subscription management
• Device management
• Revenue dashboard
• Support tickets
• System health

=================================================
DATABASE DESIGN
=================================================

Generate complete Azure SQL schema.

Include:

Users
Subscriptions
Devices
Notifications
Messages
Contacts
Files
Photos
PairingTokens
AuditLogs

Produce:

• ERD
• SQL creation scripts
• Relationships
• Indexing strategy

=================================================
API DESIGN
=================================================

Generate complete REST API.

Include:

Authentication APIs

Device APIs

Notification APIs

Contact APIs

File APIs

Photo APIs

AI APIs

Billing APIs

Provide:

OpenAPI specification

Request examples

Response examples

Error handling

=================================================
SECURITY
=================================================

Implement:

TLS 1.3

Encrypted storage

Azure Key Vault

Device trust validation

Role-based security

Multi-factor authentication

Audit logging

Session management

Pairing token expiration

=================================================
MONETIZATION
=================================================

Free Tier

• 1 device
• Notifications
• Clipboard sync

Pro Tier

$4.99/month

• File transfer
• Photos
• Contacts

Premium Tier

$9.99/month

• AI search
• Summaries
• Unlimited devices

Enterprise Tier

Custom pricing

• SSO
• Teams integration
• Central management

Create complete subscription architecture.

=================================================
FUTURE INTEGRATIONS
=================================================

Microsoft Teams

Dynamics 365

Salesforce

Google Workspace

Outlook

OneDrive

SharePoint

Generate extension framework for future integrations.

=================================================
DEVOPS
=================================================

Create:

Azure DevOps pipelines

GitHub Actions

Infrastructure as Code

Terraform templates

Deployment scripts

Monitoring

Logging

Alerting

=================================================
DELIVERABLES
=================================================

Generate:

1. Complete architecture
2. Database schema
3. API specifications
4. Source code structure
5. Flutter project structure
6. Backend project structure
7. Azure architecture diagrams
8. ERD
9. Wireframes
10. User stories
11. Sprint plan
12. Product backlog
13. Deployment guide
14. Security documentation
15. Business plan
16. Revenue projections
17. Store submission requirements
18. Play Store listing content
19. Microsoft Store listing content

Provide production-grade code and architecture.

Build for scalability to 100,000+ users.


-------------------------------------------------

Using the approved PixelBridge architecture, generate the actual source code for Phase 1 MVP.

Deliver a complete runnable solution.

Phase 1 Features:

1. User Login
2. Device Pairing
3. Notification Sync
4. Clipboard Sync
5. Battery Monitoring
6. Device Dashboard

Create:

- Flutter Android App
- Flutter Windows App
- ASP.NET Core Web API
- Azure SignalR integration
- Azure SQL integration

Generate code in production-ready folder structure.

Do not provide pseudocode.

Output actual source files.

Include:
- Models
- DTOs
- Controllers
- Services
- Repositories
- SignalR Hubs
- Authentication
- Logging
- Unit Tests

Buildable and runnable.

--------------------------------------------------

Transform PixelBridge from MVP into a commercial SaaS product.

Add:

- Stripe Billing
- Google Play Billing
- Microsoft Store Billing
- Subscription Enforcement
- Trial Management
- License Validation
- Referral System
- Affiliate Program
- Customer Support Portal

Generate all required code, tables, APIs, workflows, and UI.

