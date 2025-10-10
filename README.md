# 💰 Clarity-Based Pocket Savings Challenge

A smart contract-powered savings challenge that helps users build consistent saving habits through gamified deposits and early withdrawal penalties.

## 🎯 What It Does

The Pocket Savings Challenge encourages users to save small amounts regularly by:
- 🔒 Locking deposits for specified periods
- 💸 Applying penalties for early withdrawals (20% default)
- 🎖️ Tracking progress toward savings goals
- ⏰ Supporting daily/weekly deposit frequencies

## 🚀 Getting Started

### Starting a Challenge

```clarity
(contract-call? .clarity-based-pocket-savings-challenge start-challenge
  u50000000  ;; target: 50 STX
  u1008      ;; duration: ~1 week (144 blocks/day * 7)
  u144       ;; frequency: daily deposits (144 blocks)
)
```

### Making Deposits

```clarity
(contract-call? .clarity-based-pocket-savings-challenge make-deposit
  u5000000   ;; 5 STX deposit
)
```

### Withdrawing (with potential penalty)

```clarity
(contract-call? .clarity-based-pocket-savings-challenge withdraw-deposit
  u1         ;; deposit ID
)
```

## 📊 Contract Functions

### Public Functions
- **`start-challenge`** - Begin a new savings challenge
- **`make-deposit`** - Add funds to your challenge
- **`withdraw-deposit`** - Withdraw a specific deposit (penalties apply if early)
- **`complete-challenge`** - Mark challenge as complete when target is met

### Read-Only Functions
- **`get-challenge`** - View challenge details for a participant
- **`get-deposit`** - Get specific deposit information
- **`get-challenge-progress`** - Check progress percentage and remaining time
- **`get-contract-settings`** - View current contract parameters

## ⚙️ Settings

| Parameter | Default Value | Description |
|-----------|---------------|-------------|
| Challenge Fee | 0.01 STX | One-time fee to start a challenge |
| Penalty Rate | 20% | Penalty for early withdrawal |
| Min Deposit | 1 STX | Minimum deposit amount |

## 🔧 Development

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet)
- Node.js 16+

### Setup
```bash
git clone <repository-url>
cd clarity-based-pocket-savings-challenge
clarinet check
```

### Testing
```bash
clarinet test
```

### Deployment
```bash
clarinet deploy --network testnet
```

## 💡 Usage Examples

### 30-Day Challenge (1 STX per day)
```clarity
;; Start 30-day challenge targeting 30 STX
(start-challenge u30000000 u4320 u144)

;; Make daily 1 STX deposits
(make-deposit u1000000)
```

### Weekly Saver (5 STX per week)
```clarity
;; Start 12-week challenge targeting 60 STX
(start-challenge u60000000 u12096 u1008)

;; Make weekly 5 STX deposits
(make-deposit u5000000)
```

## 🛡️ Security Features

- ✅ Participant-specific deposit tracking
- ✅ Block-height based time locks
- ✅ Penalty system for early withdrawals
- ✅ Owner-only administrative functions
- ✅ Input validation and error handling

## 📝 License

MIT License - build responsibly! 🏗️

---

*Happy saving! 💰*
