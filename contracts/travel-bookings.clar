;; Travel Bookings Contract
;; Manage hotel bookings, tour reservations, and automated refund processing with reputation scoring

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_PROPERTY_NOT_FOUND (err u101))
(define-constant ERR_BOOKING_NOT_FOUND (err u102))
(define-constant ERR_INVALID_DATES (err u103))
(define-constant ERR_INSUFFICIENT_PAYMENT (err u104))
(define-constant ERR_BOOKING_CANCELLED (err u105))
(define-constant ERR_REFUND_NOT_ALLOWED (err u106))
(define-constant ERR_ALREADY_REVIEWED (err u107))
(define-constant ERR_INVALID_RATING (err u108))
(define-constant ERR_NOT_AVAILABLE (err u109))

;; Status constants
(define-constant STATUS_ACTIVE u0)
(define-constant STATUS_BOOKED u1)
(define-constant STATUS_COMPLETED u2)
(define-constant STATUS_CANCELLED u3)
(define-constant STATUS_REFUNDED u4)

;; Property types
(define-constant PROPERTY_HOTEL u0)
(define-constant PROPERTY_RESORT u1)
(define-constant PROPERTY_APARTMENT u2)
(define-constant PROPERTY_VILLA u3)

;; Data Variables
(define-data-var next-property-id uint u1)
(define-data-var next-booking-id uint u1)
(define-data-var next-review-id uint u1)
(define-data-var total-properties uint u0)
(define-data-var total-bookings uint u0)
(define-data-var total-revenue uint u0)
(define-data-var platform-fee-rate uint u500) ;; 5% platform fee

;; Data Maps
(define-map properties
  { property-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    location: (string-ascii 100),
    property-type: uint,
    host: principal,
    base-price: uint,
    total-rooms: uint,
    available-rooms: uint,
    amenities: (string-ascii 300),
    check-in-time: uint,
    check-out-time: uint,
    cancellation-policy: uint,
    total-rating: uint,
    review-count: uint,
    verified: bool,
    active: bool,
    created-at: uint
  }
)

(define-map bookings
  { booking-id: uint }
  {
    property-id: uint,
    guest: principal,
    check-in-date: uint,
    check-out-date: uint,
    guest-count: uint,
    room-count: uint,
    total-amount: uint,
    platform-fee: uint,
    host-earnings: uint,
    status: uint,
    special-requests: (string-ascii 300),
    booking-date: uint,
    confirmation-code: (string-ascii 20),
    refund-amount: uint,
    reviewed: bool
  }
)

(define-map reviews
  { review-id: uint }
  {
    booking-id: uint,
    property-id: uint,
    guest: principal,
    rating: uint,
    comment: (string-ascii 500),
    cleanliness-rating: uint,
    location-rating: uint,
    service-rating: uint,
    value-rating: uint,
    recommend: bool,
    verified: bool,
    helpful-votes: uint,
    created-at: uint
  }
)

(define-map host-profiles
  { host: principal }
  {
    name: (string-ascii 100),
    bio: (string-ascii 500),
    response-rate: uint,
    response-time: uint,
    total-properties: uint,
    total-bookings: uint,
    total-earnings: uint,
    host-rating: uint,
    verified: bool,
    joined-date: uint,
    last-active: uint
  }
)

(define-map guest-profiles
  { guest: principal }
  {
    name: (string-ascii 100),
    total-bookings: uint,
    total-spent: uint,
    guest-rating: uint,
    verified: bool,
    joined-date: uint,
    last-booking: uint
  }
)

(define-map availability-calendar
  { property-id: uint, date: uint }
  {
    available-rooms: uint,
    price: uint,
    minimum-stay: uint,
    blocked: bool
  }
)

(define-map cancellation-policies
  { policy-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 300),
    free-cancellation-hours: uint,
    partial-refund-hours: uint,
    partial-refund-percentage: uint,
    no-refund-hours: uint
  }
)

;; Public Functions

;; Register a new property
(define-public (register-property
    (name (string-ascii 100))
    (description (string-ascii 500))
    (location (string-ascii 100))
    (property-type uint)
    (base-price uint)
    (total-rooms uint)
    (amenities (string-ascii 300))
    (cancellation-policy uint))
  (let
    (
      (property-id (var-get next-property-id))
      (current-time block-height)
    )
    (asserts! (> base-price u0) ERR_INSUFFICIENT_PAYMENT)
    (asserts! (> total-rooms u0) ERR_INVALID_DATES)
    
    (map-set properties
      { property-id: property-id }
      {
        name: name,
        description: description,
        location: location,
        property-type: property-type,
        host: tx-sender,
        base-price: base-price,
        total-rooms: total-rooms,
        available-rooms: total-rooms,
        amenities: amenities,
        check-in-time: u14, ;; 2 PM
        check-out-time: u11, ;; 11 AM
        cancellation-policy: cancellation-policy,
        total-rating: u0,
        review-count: u0,
        verified: false,
        active: true,
        created-at: current-time
      }
    )
    
    ;; Initialize host profile if not exists
    (update-host-profile tx-sender)
    
    (var-set next-property-id (+ property-id u1))
    (var-set total-properties (+ (var-get total-properties) u1))
    
    (ok property-id)
  )
)

;; Create a new booking
(define-public (create-booking
    (property-id uint)
    (check-in-date uint)
    (check-out-date uint)
    (guest-count uint)
    (room-count uint)
    (special-requests (string-ascii 300)))
  (let
    (
      (booking-id (var-get next-booking-id))
      (property-data (unwrap! (map-get? properties { property-id: property-id }) ERR_PROPERTY_NOT_FOUND))
      (nights (- check-out-date check-in-date))
      (total-amount (* (* (get base-price property-data) room-count) nights))
      (platform-fee (/ (* total-amount (var-get platform-fee-rate)) u10000))
      (host-earnings (- total-amount platform-fee))
      (confirmation-code (generate-confirmation-code booking-id))
    )
    (asserts! (get active property-data) ERR_NOT_AVAILABLE)
    (asserts! (> check-out-date check-in-date) ERR_INVALID_DATES)
    (asserts! (>= (get available-rooms property-data) room-count) ERR_NOT_AVAILABLE)
    (asserts! (> guest-count u0) ERR_INVALID_DATES)
    
    ;; Transfer payment from guest to contract
    (try! (stx-transfer? total-amount tx-sender (as-contract tx-sender)))
    
    ;; Update property availability
    (map-set properties
      { property-id: property-id }
      (merge property-data { available-rooms: (- (get available-rooms property-data) room-count) })
    )
    
    ;; Create booking record
    (map-set bookings
      { booking-id: booking-id }
      {
        property-id: property-id,
        guest: tx-sender,
        check-in-date: check-in-date,
        check-out-date: check-out-date,
        guest-count: guest-count,
        room-count: room-count,
        total-amount: total-amount,
        platform-fee: platform-fee,
        host-earnings: host-earnings,
        status: STATUS_BOOKED,
        special-requests: special-requests,
        booking-date: block-height,
        confirmation-code: confirmation-code,
        refund-amount: u0,
        reviewed: false
      }
    )
    
    ;; Update guest profile
    (update-guest-profile tx-sender total-amount)
    
    (var-set next-booking-id (+ booking-id u1))
    (var-set total-bookings (+ (var-get total-bookings) u1))
    
    (ok booking-id)
  )
)

;; Cancel booking and process refund
(define-public (cancel-booking (booking-id uint))
  (let
    (
      (booking-data (unwrap! (map-get? bookings { booking-id: booking-id }) ERR_BOOKING_NOT_FOUND))
      (property-data (unwrap! (map-get? properties { property-id: (get property-id booking-data) }) ERR_PROPERTY_NOT_FOUND))
      (refund-amount (calculate-refund booking-id))
    )
    (asserts! (is-eq (get guest booking-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status booking-data) STATUS_BOOKED) ERR_BOOKING_CANCELLED)
    
    ;; Process refund if applicable
    (if (> refund-amount u0)
      (try! (as-contract (stx-transfer? refund-amount tx-sender (get guest booking-data))))
      true
    )
    
    ;; Update booking status
    (map-set bookings
      { booking-id: booking-id }
      (merge booking-data {
        status: STATUS_CANCELLED,
        refund-amount: refund-amount
      })
    )
    
    ;; Restore room availability
    (map-set properties
      { property-id: (get property-id booking-data) }
      (merge property-data { 
        available-rooms: (+ (get available-rooms property-data) (get room-count booking-data))
      })
    )
    
    (ok refund-amount)
  )
)

;; Complete stay and release payment to host
(define-public (complete-stay (booking-id uint))
  (let
    (
      (booking-data (unwrap! (map-get? bookings { booking-id: booking-id }) ERR_BOOKING_NOT_FOUND))
      (property-data (unwrap! (map-get? properties { property-id: (get property-id booking-data) }) ERR_PROPERTY_NOT_FOUND))
    )
    (asserts! (or (is-eq tx-sender (get guest booking-data)) (is-eq tx-sender (get host property-data))) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status booking-data) STATUS_BOOKED) ERR_BOOKING_CANCELLED)
    (asserts! (>= block-height (get check-out-date booking-data)) ERR_INVALID_DATES)
    
    ;; Transfer payment to host
    (try! (as-contract (stx-transfer? (get host-earnings booking-data) tx-sender (get host property-data))))
    
    ;; Update booking status
    (map-set bookings
      { booking-id: booking-id }
      (merge booking-data { status: STATUS_COMPLETED })
    )
    
    ;; Update total revenue
    (var-set total-revenue (+ (var-get total-revenue) (get total-amount booking-data)))
    
    (ok true)
  )
)

;; Submit a review for a completed booking
(define-public (submit-review
    (booking-id uint)
    (rating uint)
    (comment (string-ascii 500))
    (cleanliness-rating uint)
    (location-rating uint)
    (service-rating uint)
    (value-rating uint)
    (recommend bool))
  (let
    (
      (review-id (var-get next-review-id))
      (booking-data (unwrap! (map-get? bookings { booking-id: booking-id }) ERR_BOOKING_NOT_FOUND))
      (property-data (unwrap! (map-get? properties { property-id: (get property-id booking-data) }) ERR_PROPERTY_NOT_FOUND))
    )
    (asserts! (is-eq (get guest booking-data) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status booking-data) STATUS_COMPLETED) ERR_BOOKING_CANCELLED)
    (asserts! (not (get reviewed booking-data)) ERR_ALREADY_REVIEWED)
    (asserts! (and (>= rating u1) (<= rating u5)) ERR_INVALID_RATING)
    
    ;; Create review
    (map-set reviews
      { review-id: review-id }
      {
        booking-id: booking-id,
        property-id: (get property-id booking-data),
        guest: tx-sender,
        rating: rating,
        comment: comment,
        cleanliness-rating: cleanliness-rating,
        location-rating: location-rating,
        service-rating: service-rating,
        value-rating: value-rating,
        recommend: recommend,
        verified: true,
        helpful-votes: u0,
        created-at: block-height
      }
    )
    
    ;; Update property rating
    (let
      (
        (new-review-count (+ (get review-count property-data) u1))
        (new-total-rating (+ (get total-rating property-data) rating))
      )
      (map-set properties
        { property-id: (get property-id booking-data) }
        (merge property-data {
          total-rating: new-total-rating,
          review-count: new-review-count
        })
      )
    )
    
    ;; Mark booking as reviewed
    (map-set bookings
      { booking-id: booking-id }
      (merge booking-data { reviewed: true })
    )
    
    (var-set next-review-id (+ review-id u1))
    
    (ok review-id)
  )
)

;; Update property availability and pricing
(define-public (update-availability
    (property-id uint)
    (date uint)
    (available-rooms uint)
    (price uint)
    (minimum-stay uint))
  (let
    (
      (property-data (unwrap! (map-get? properties { property-id: property-id }) ERR_PROPERTY_NOT_FOUND))
    )
    (asserts! (is-eq (get host property-data) tx-sender) ERR_UNAUTHORIZED)
    
    (map-set availability-calendar
      { property-id: property-id, date: date }
      {
        available-rooms: available-rooms,
        price: price,
        minimum-stay: minimum-stay,
        blocked: false
      }
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get property information
(define-read-only (get-property (property-id uint))
  (map-get? properties { property-id: property-id })
)

;; Get booking information
(define-read-only (get-booking (booking-id uint))
  (map-get? bookings { booking-id: booking-id })
)

;; Get review information
(define-read-only (get-review (review-id uint))
  (map-get? reviews { review-id: review-id })
)

;; Get host profile
(define-read-only (get-host-profile (host principal))
  (map-get? host-profiles { host: host })
)

;; Get guest profile
(define-read-only (get-guest-profile (guest principal))
  (map-get? guest-profiles { guest: guest })
)

;; Get property average rating
(define-read-only (get-property-rating (property-id uint))
  (match (map-get? properties { property-id: property-id })
    property-data
    (if (> (get review-count property-data) u0)
      (/ (get total-rating property-data) (get review-count property-data))
      u0
    )
    u0
  )
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-properties: (var-get total-properties),
    total-bookings: (var-get total-bookings),
    total-revenue: (var-get total-revenue),
    platform-fee-rate: (var-get platform-fee-rate)
  }
)

;; Check availability for specific dates
(define-read-only (check-availability (property-id uint) (check-in uint) (check-out uint) (rooms uint))
  (match (map-get? properties { property-id: property-id })
    property-data
    (if (and (get active property-data) (>= (get available-rooms property-data) rooms))
      {
        available: true,
        price: (get base-price property-data),
        max-rooms: (get available-rooms property-data)
      }
      {
        available: false,
        price: u0,
        max-rooms: u0
      }
    )
    {
      available: false,
      price: u0,
      max-rooms: u0
    }
  )
)

;; Private Functions

;; Calculate refund amount based on cancellation policy
(define-private (calculate-refund (booking-id uint))
  (match (map-get? bookings { booking-id: booking-id })
    booking-data
    (let
      (
        (hours-until-checkin (- (get check-in-date booking-data) block-height))
        (total-amount (get total-amount booking-data))
      )
      (if (>= hours-until-checkin u48) ;; 48 hours
        total-amount ;; Full refund
        (if (>= hours-until-checkin u24) ;; 24 hours
          (/ (* total-amount u50) u100) ;; 50% refund
          u0 ;; No refund
        )
      )
    )
    u0
  )
)

;; Generate confirmation code
(define-private (generate-confirmation-code (booking-id uint))
  "CONF123456789012345"
)

;; Update host profile
(define-private (update-host-profile (host principal))
  (let
    (
      (current-profile (default-to
        {
          name: "",
          bio: "",
          response-rate: u100,
          response-time: u24,
          total-properties: u0,
          total-bookings: u0,
          total-earnings: u0,
          host-rating: u5,
          verified: false,
          joined-date: block-height,
          last-active: block-height
        }
        (map-get? host-profiles { host: host })
      ))
    )
    (map-set host-profiles
      { host: host }
      (merge current-profile {
        total-properties: (+ (get total-properties current-profile) u1),
        last-active: block-height
      })
    )
  )
)

;; Update guest profile
(define-private (update-guest-profile (guest principal) (amount uint))
  (let
    (
      (current-profile (default-to
        {
          name: "",
          total-bookings: u0,
          total-spent: u0,
          guest-rating: u5,
          verified: false,
          joined-date: block-height,
          last-booking: block-height
        }
        (map-get? guest-profiles { guest: guest })
      ))
    )
    (map-set guest-profiles
      { guest: guest }
      (merge current-profile {
        total-bookings: (+ (get total-bookings current-profile) u1),
        total-spent: (+ (get total-spent current-profile) amount),
        last-booking: block-height
      })
    )
  )
)
