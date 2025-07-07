# 🏠 Smart Rent Payment Contract

A comprehensive Clarity smart contract for automating rental payments, late fees, and tenant-landlord interactions on the Stacks blockchain.

## ✨ Features

- 🏡 **Property Management**: Create and manage rental properties
- 👥 **Tenant Management**: Add tenants with lease agreements  
- 💰 **Automated Rent Payments**: Process rent with automatic late fee calculation
- 📊 **Payment History**: Complete transaction records and receipts
- ⏰ **Smart Reminders**: Automated payment reminders for tenants and landlords
- 🔒 **Security Deposits**: Track and manage tenant deposits
- 📅 **Grace Periods**: Configurable grace periods before late fees apply

## 🚀 Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Stacks CLI tools
- Node.js (for testing)

### Installation

1. Clone the repository
```bash
git clone https://github.com/your-username/Smart-Rent-Payment-Contract.git
cd Smart-Rent-Payment-Contract
```

2. Install dependencies
```bash
npm install
```

3. Run tests
```bash
clarinet test
```

## 📖 Usage

### For Landlords

#### 1. Create a Property 🏢
```clarity
(contract-call? .Smart-Rent-Payment-Contract create-property 
  "123 Main St, Apt 2B" 
  u1500000000  ;; $1500 in microSTX
  u500         ;; 5% late fee rate
  u7)          ;; 7-day grace period
```

#### 2. Add a Tenant 👤
```clarity
(contract-call? .Smart-Rent-Payment-Contract add-tenant
  u1                    ;; property-id
  'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE  ;; tenant address
  u1640995200          ;; lease start (Unix timestamp)
  u1672531200          ;; lease end (Unix timestamp)  
  u3000000000)         ;; security deposit
```

#### 3. Manage Reminders 📬
```clarity
(contract-call? .Smart-Rent-Payment-Contract update-reminder-settings
  u1      ;; property-id
  u3      ;; remind 3 days before due date
  true)   ;; enable auto-reminders
```

### For Tenants

#### 1. Pay Rent 💳
```clarity
(contract-call? .Smart-Rent-Payment-Contract pay-rent
  u1              ;; property-id
  u1500000000)    ;; payment amount in microSTX
```

#### 2. Check Payment Status 📋
```clarity
(contract-call? .Smart-Rent-Payment-Contract check-payment-due u1)
```

### Read-Only Functions

#### Get Property Details 🏠
```clarity
(contract-call? .Smart-Rent-Payment-Contract get-property u1)
```

#### View Tenancy Information 📄
```clarity
(contract-call? .Smart-Rent-Payment-Contract get-tenancy u1)
```

#### Check Tenant Balance 💰
```clarity
(contract-call? .Smart-Rent-Payment-Contract get-tenant-balance 
  u1 'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE)
```

#### Get Payment History 📊
```clarity
(contract-call? .Smart-Rent-Payment-Contract get-payment-history u1)
```

## 🔧 Contract Functions

### Public Functions

| Function | Description | Parameters |
|----------|-------------|------------|
| `create-property` | Creates a new rental property | address, monthly-rent, late-fee-rate, grace-period-days |
| `add-tenant` | Adds tenant to property with lease terms | property-id, tenant, lease-start, lease-end, security-deposit |
| `pay-rent` | Process rent payment with late fees | property-id, amount |
| `send-payment-reminder` | Send payment reminder | property-id |
| `update-reminder-settings` | Configure reminder preferences | property-id, reminder-days-before, auto-reminders |
| `terminate-tenancy` | End tenancy agreement | property-id |

### Read-Only Functions

| Function | Description | Returns |
|----------|-------------|---------|
| `get-property` | Property details | Property info or none |
| `get-tenancy` | Tenancy agreement details | Tenancy info or none |
| `get-tenant-balance` | Outstanding balances | Balance info or none |
| `get-payment-history` | Payment transaction details | Payment record or none |
| `check-payment-due` | Current payment status | Due date, amount, late fees |
| `get-property-count` | Total properties created | Number of properties |
| `get-payment-count` | Total payments processed | Number of payments |

## 💡 Key Features Explained

### Late Fee Calculation 📈
- Late fees are calculated as a percentage of monthly rent
- Grace period (configurable) before late fees apply
- Automatic calculation during payment processing

### Payment Tracking 📝
- Complete payment history with timestamps
- Distinguishes between rent payments and fees
- Links payments to specific properties and tenants

### Reminder System 🔔
- Configurable reminder timing (days before due date)
- Auto-reminder functionality
- Tracks last reminder sent to prevent spam

### Security Features 🛡️
- Landlord-only property management functions
- Tenant-only payment functions
- Prevents duplicate tenancies on same property
- Input validation for all parameters

## 🎯 Error Codes

| Code | Description |
|------|-------------|
| u100 | Owner only function |
| u101 | Resource not found |
| u102 | Resource already exists |
| u103 | Unauthorized access |
| u104 | Invalid amount |
| u105 | Payment not due yet |
| u106 | Insufficient payment amount |
| u107 | Property already occupied |

## 🧪 Testing

Run the test suite:
```bash
clarinet test
```

Deploy to testnet:
```bash
clarinet deploy --testnet
```

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'Add amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

## 📄 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## 🆘 Support

For support and questions:
- Create an issue on GitHub
- Contact the development team
- Check the Stacks documentation

---

Built with ❤️ on the Stacks blockchain
