;; Book Publishing DAO Smart Contract
;; A decentralized platform for independent book publishing with automatic royalty distribution

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-invalid-price (err u105))
(define-constant err-invalid-percentage (err u106))
(define-constant err-contract-paused (err u107))
(define-constant err-already-purchased (err u108))
(define-constant err-no-earnings (err u109))
(define-constant err-transfer-failed (err u110))

;; Data Variables
(define-data-var next-author-id uint u1)
(define-data-var next-book-id uint u1)
(define-data-var next-purchase-id uint u1)
(define-data-var platform-fee-percentage uint u5) ;; 5% default platform fee
(define-data-var platform-revenue uint u0)
(define-data-var contract-paused bool false)

;; Data Maps

;; Author registry with profile information
(define-map authors
  { author-id: uint }
  {
    wallet: principal,
    name: (string-ascii 100),
    bio: (string-utf8 500),
    registered-at: uint,
    total-books: uint,
    total-earnings: uint,
    is-active: bool
  }
)

;; Mapping wallet addresses to author IDs
(define-map wallet-to-author-id
  { wallet: principal }
  { author-id: uint }
)

;; Book catalog with metadata and sales information
(define-map books
  { book-id: uint }
  {
    author-id: uint,
    title: (string-utf8 200),
    description: (string-utf8 1000),
    isbn: (string-ascii 20),
    price: uint,
    published-at: uint,
    total-sales: uint,
    total-revenue: uint,
    is-available: bool
  }
)

;; Purchase records for tracking all transactions
(define-map purchases
  { purchase-id: uint }
  {
    book-id: uint,
    buyer: principal,
    author-id: uint,
    amount-paid: uint,
    platform-fee: uint,
    author-payment: uint,
    purchased-at: uint
  }
)

;; Track which books each reader has purchased
(define-map reader-purchases
  { buyer: principal, book-id: uint }
  { purchase-id: uint, purchased-at: uint }
)

;; Author earnings available for withdrawal
(define-map author-balances
  { author-id: uint }
  { available-balance: uint, total-withdrawn: uint }
)

;; Read-only functions

(define-read-only (get-author (author-id uint))
  (map-get? authors { author-id: author-id })
)

(define-read-only (get-author-by-wallet (wallet principal))
  (match (map-get? wallet-to-author-id { wallet: wallet })
    author-data (map-get? authors { author-id: (get author-id author-data) })
    none
  )
)

(define-read-only (get-book (book-id uint))
  (map-get? books { book-id: book-id })
)

(define-read-only (get-purchase (purchase-id uint))
  (map-get? purchases { purchase-id: purchase-id })
)

(define-read-only (has-purchased-book (buyer principal) (book-id uint))
  (is-some (map-get? reader-purchases { buyer: buyer, book-id: book-id }))
)

(define-read-only (get-reader-purchase (buyer principal) (book-id uint))
  (map-get? reader-purchases { buyer: buyer, book-id: book-id })
)

(define-read-only (get-author-balance (author-id uint))
  (default-to { available-balance: u0, total-withdrawn: u0 }
    (map-get? author-balances { author-id: author-id }))
)

(define-read-only (get-platform-fee-percentage)
  (ok (var-get platform-fee-percentage))
)

(define-read-only (get-platform-revenue)
  (ok (var-get platform-revenue))
)

(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-next-author-id)
  (ok (var-get next-author-id))
)

(define-read-only (get-next-book-id)
  (ok (var-get next-book-id))
)

(define-read-only (calculate-platform-fee (price uint))
  (ok (/ (* price (var-get platform-fee-percentage)) u100))
)

(define-read-only (calculate-author-payment (price uint))
  (let
    (
      (fee (/ (* price (var-get platform-fee-percentage)) u100))
    )
    (ok (- price fee))
  )
)

;; Public functions

;; Register a new author on the platform
(define-public (register-author (name (string-ascii 100)) (bio (string-utf8 500)))
  (let
    (
      (author-id (var-get next-author-id))
      (caller tx-sender)
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (is-none (map-get? wallet-to-author-id { wallet: caller })) err-already-exists)
    
    (map-set authors
      { author-id: author-id }
      {
        wallet: caller,
        name: name,
        bio: bio,
        registered-at: stacks-block-height,
        total-books: u0,
        total-earnings: u0,
        is-active: true
      }
    )
    
    (map-set wallet-to-author-id
      { wallet: caller }
      { author-id: author-id }
    )
    
    (map-set author-balances
      { author-id: author-id }
      { available-balance: u0, total-withdrawn: u0 }
    )
    
    (var-set next-author-id (+ author-id u1))
    (ok author-id)
  )
)

;; Publish a new book
(define-public (publish-book 
    (title (string-utf8 200))
    (description (string-utf8 1000))
    (isbn (string-ascii 20))
    (price uint))
  (let
    (
      (book-id (var-get next-book-id))
      (caller tx-sender)
      (author-data (unwrap! (map-get? wallet-to-author-id { wallet: caller }) err-unauthorized))
      (author-id (get author-id author-data))
      (author-info (unwrap! (map-get? authors { author-id: author-id }) err-not-found))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (> price u0) err-invalid-price)
    (asserts! (get is-active author-info) err-unauthorized)
    
    (map-set books
      { book-id: book-id }
      {
        author-id: author-id,
        title: title,
        description: description,
        isbn: isbn,
        price: price,
        published-at: stacks-block-height,
        total-sales: u0,
        total-revenue: u0,
        is-available: true
      }
    )
    
    (map-set authors
      { author-id: author-id }
      (merge author-info { total-books: (+ (get total-books author-info) u1) })
    )
    
    (var-set next-book-id (+ book-id u1))
    (ok book-id)
  )
)

;; Purchase a book and distribute payment
(define-public (purchase-book (book-id uint))
  (let
    (
      (purchase-id (var-get next-purchase-id))
      (buyer tx-sender)
      (book-info (unwrap! (map-get? books { book-id: book-id }) err-not-found))
      (author-id (get author-id book-info))
      (author-info (unwrap! (map-get? authors { author-id: author-id }) err-not-found))
      (price (get price book-info))
      (platform-fee (/ (* price (var-get platform-fee-percentage)) u100))
      (author-payment (- price platform-fee))
      (author-balance (get-author-balance author-id))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (get is-available book-info) err-not-found)
    (asserts! (not (has-purchased-book buyer book-id)) err-already-purchased)
    
    ;; Transfer payment from buyer to contract
    (unwrap! (stx-transfer? price buyer (as-contract tx-sender)) err-transfer-failed)
    
    ;; Record the purchase
    (map-set purchases
      { purchase-id: purchase-id }
      {
        book-id: book-id,
        buyer: buyer,
        author-id: author-id,
        amount-paid: price,
        platform-fee: platform-fee,
        author-payment: author-payment,
        purchased-at: stacks-block-height
      }
    )
    
    ;; Track reader purchase
    (map-set reader-purchases
      { buyer: buyer, book-id: book-id }
      { purchase-id: purchase-id, purchased-at: stacks-block-height }
    )
    
    ;; Update book statistics
    (map-set books
      { book-id: book-id }
      (merge book-info {
        total-sales: (+ (get total-sales book-info) u1),
        total-revenue: (+ (get total-revenue book-info) price)
      })
    )
    
    ;; Update author balance
    (map-set author-balances
      { author-id: author-id }
      {
        available-balance: (+ (get available-balance author-balance) author-payment),
        total-withdrawn: (get total-withdrawn author-balance)
      }
    )
    
    ;; Update author total earnings
    (map-set authors
      { author-id: author-id }
      (merge author-info {
        total-earnings: (+ (get total-earnings author-info) author-payment)
      })
    )
    
    ;; Add platform fee to platform revenue
    (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
    (var-set next-purchase-id (+ purchase-id u1))
    
    (ok purchase-id)
  )
)

;; Author withdraws their earnings
(define-public (withdraw-earnings)
  (let
    (
      (caller tx-sender)
      (author-data (unwrap! (map-get? wallet-to-author-id { wallet: caller }) err-unauthorized))
      (author-id (get author-id author-data))
      (balance-info (get-author-balance author-id))
      (available-balance (get available-balance balance-info))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (> available-balance u0) err-no-earnings)
    
    ;; Transfer earnings to author
    (unwrap! (as-contract (stx-transfer? available-balance tx-sender caller)) err-transfer-failed)
    
    ;; Update author balance
    (map-set author-balances
      { author-id: author-id }
      {
        available-balance: u0,
        total-withdrawn: (+ (get total-withdrawn balance-info) available-balance)
      }
    )
    
    (ok available-balance)
  )
)

;; Update book price (author only)
(define-public (update-book-price (book-id uint) (new-price uint))
  (let
    (
      (caller tx-sender)
      (book-info (unwrap! (map-get? books { book-id: book-id }) err-not-found))
      (author-data (unwrap! (map-get? wallet-to-author-id { wallet: caller }) err-unauthorized))
      (author-id (get author-id author-data))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (is-eq author-id (get author-id book-info)) err-unauthorized)
    (asserts! (> new-price u0) err-invalid-price)
    
    (map-set books
      { book-id: book-id }
      (merge book-info { price: new-price })
    )
    
    (ok true)
  )
)

;; Toggle book availability (author only)
(define-public (toggle-book-availability (book-id uint))
  (let
    (
      (caller tx-sender)
      (book-info (unwrap! (map-get? books { book-id: book-id }) err-not-found))
      (author-data (unwrap! (map-get? wallet-to-author-id { wallet: caller }) err-unauthorized))
      (author-id (get author-id author-data))
      (current-status (get is-available book-info))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (is-eq author-id (get author-id book-info)) err-unauthorized)
    
    (map-set books
      { book-id: book-id }
      (merge book-info { is-available: (not current-status) })
    )
    
    (ok (not current-status))
  )
)

;; Update author profile information
(define-public (update-author-profile (name (string-ascii 100)) (bio (string-utf8 500)))
  (let
    (
      (caller tx-sender)
      (author-data (unwrap! (map-get? wallet-to-author-id { wallet: caller }) err-unauthorized))
      (author-id (get author-id author-data))
      (author-info (unwrap! (map-get? authors { author-id: author-id }) err-not-found))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    
    (map-set authors
      { author-id: author-id }
      (merge author-info { name: name, bio: bio })
    )
    
    (ok true)
  )
)

;; Admin functions

;; Update platform fee percentage (owner only)
(define-public (set-platform-fee-percentage (new-percentage uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-percentage u20) err-invalid-percentage) ;; Max 20% fee
    (var-set platform-fee-percentage new-percentage)
    (ok true)
  )
)

;; Withdraw platform revenue (owner only)
(define-public (withdraw-platform-revenue)
  (let
    (
      (revenue (var-get platform-revenue))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> revenue u0) err-no-earnings)
    
    (unwrap! (as-contract (stx-transfer? revenue tx-sender contract-owner)) err-transfer-failed)
    (var-set platform-revenue u0)
    
    (ok revenue)
  )
)

;; Pause/unpause contract (owner only)
(define-public (toggle-contract-pause)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

;; Deactivate author account (owner only - for moderation)
(define-public (deactivate-author (author-id uint))
  (let
    (
      (author-info (unwrap! (map-get? authors { author-id: author-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authors
      { author-id: author-id }
      (merge author-info { is-active: false })
    )
    
    (ok true)
  )
)

;; Reactivate author account (owner only)
(define-public (reactivate-author (author-id uint))
  (let
    (
      (author-info (unwrap! (map-get? authors { author-id: author-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authors
      { author-id: author-id }
      (merge author-info { is-active: true })
    )
    
    (ok true)
  )
)

;; title: book-publishing-dao
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

