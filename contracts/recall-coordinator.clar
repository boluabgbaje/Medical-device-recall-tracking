;; Medical Device Recall Tracking System - Recall Coordinator Contract
;; Track device recalls, identify affected facilities, send notifications, coordinate replacements, and verify recall completion

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-severity (err u105))
(define-constant err-already-notified (err u106))
(define-constant err-not-acknowledged (err u107))
(define-constant err-recall-not-active (err u108))
(define-constant err-replacement-exists (err u109))
(define-constant err-invalid-input (err u110))

;; Data Variables
(define-data-var device-counter uint u0)
(define-data-var recall-counter uint u0)
(define-data-var notification-counter uint u0)
(define-data-var replacement-counter uint u0)

;; Device severity levels
(define-constant severity-critical u1)
(define-constant severity-major u2)
(define-constant severity-minor u3)

;; Recall status
(define-constant status-active u1)
(define-constant status-in-progress u2)
(define-constant status-completed u3)
(define-constant status-cancelled u4)

;; Replacement status
(define-constant replacement-requested u1)
(define-constant replacement-shipped u2)
(define-constant replacement-completed u3)

;; Data Maps

;; Store device information
(define-map devices
  { device-id: uint }
  {
    manufacturer: (string-ascii 100),
    model: (string-ascii 100),
    serial-number: (string-ascii 100),
    facility: principal,
    registered-at: uint,
    active: bool
  }
)

;; Store recall information
(define-map recalls
  { recall-id: uint }
  {
    initiator: principal,
    device-model: (string-ascii 100),
    severity: uint,
    reason: (string-ascii 500),
    affected-batch: (string-ascii 100),
    status: uint,
    initiated-at: uint,
    completed-at: (optional uint),
    total-devices: uint,
    devices-replaced: uint
  }
)

;; Track which devices are affected by which recalls
(define-map device-recalls
  { device-id: uint, recall-id: uint }
  { affected: bool }
)

;; Store facility notifications
(define-map facility-notifications
  { notification-id: uint }
  {
    recall-id: uint,
    facility: principal,
    device-id: uint,
    notified-at: uint,
    acknowledged: bool,
    acknowledged-at: (optional uint)
  }
)

;; Track notification by facility and recall
(define-map facility-recall-notifications
  { facility: principal, recall-id: uint }
  { notification-id: uint }
)

;; Store replacement orders
(define-map replacement-orders
  { replacement-id: uint }
  {
    notification-id: uint,
    recall-id: uint,
    facility: principal,
    old-device-id: uint,
    new-serial-number: (optional (string-ascii 100)),
    status: uint,
    requested-at: uint,
    shipped-at: (optional uint),
    completed-at: (optional uint),
    tracking-number: (optional (string-ascii 100))
  }
)

;; Track replacement by notification
(define-map notification-replacements
  { notification-id: uint }
  { replacement-id: uint }
)

;; Read-only functions

(define-read-only (get-device (device-id uint))
  (map-get? devices { device-id: device-id })
)

(define-read-only (get-recall (recall-id uint))
  (map-get? recalls { recall-id: recall-id })
)

(define-read-only (get-notification (notification-id uint))
  (map-get? facility-notifications { notification-id: notification-id })
)

(define-read-only (get-replacement (replacement-id uint))
  (map-get? replacement-orders { replacement-id: replacement-id })
)

(define-read-only (is-device-affected (device-id uint) (recall-id uint))
  (default-to false 
    (get affected (map-get? device-recalls { device-id: device-id, recall-id: recall-id }))
  )
)

(define-read-only (get-facility-notification (facility principal) (recall-id uint))
  (match (map-get? facility-recall-notifications { facility: facility, recall-id: recall-id })
    entry (map-get? facility-notifications { notification-id: (get notification-id entry) })
    none
  )
)

(define-read-only (get-notification-replacement (notification-id uint))
  (match (map-get? notification-replacements { notification-id: notification-id })
    entry (map-get? replacement-orders { replacement-id: (get replacement-id entry) })
    none
  )
)

(define-read-only (get-device-counter)
  (ok (var-get device-counter))
)

(define-read-only (get-recall-counter)
  (ok (var-get recall-counter))
)

(define-read-only (get-notification-counter)
  (ok (var-get notification-counter))
)

(define-read-only (get-replacement-counter)
  (ok (var-get replacement-counter))
)

;; Public functions

;; Register a new medical device
(define-public (register-device 
    (manufacturer (string-ascii 100))
    (model (string-ascii 100))
    (serial-number (string-ascii 100))
    (facility principal)
  )
  (let
    (
      (new-device-id (+ (var-get device-counter) u1))
    )
    (asserts! (> (len manufacturer) u0) err-invalid-input)
    (asserts! (> (len model) u0) err-invalid-input)
    (asserts! (> (len serial-number) u0) err-invalid-input)
    
    (map-set devices
      { device-id: new-device-id }
      {
        manufacturer: manufacturer,
        model: model,
        serial-number: serial-number,
        facility: facility,
        registered-at: block-height,
        active: true
      }
    )
    (var-set device-counter new-device-id)
    (ok new-device-id)
  )
)

;; Initiate a new recall
(define-public (initiate-recall
    (device-model (string-ascii 100))
    (severity uint)
    (reason (string-ascii 500))
    (affected-batch (string-ascii 100))
  )
  (let
    (
      (new-recall-id (+ (var-get recall-counter) u1))
    )
    (asserts! (or (is-eq severity severity-critical) 
                  (or (is-eq severity severity-major) 
                      (is-eq severity severity-minor))) 
              err-invalid-severity)
    (asserts! (> (len device-model) u0) err-invalid-input)
    (asserts! (> (len reason) u0) err-invalid-input)
    
    (map-set recalls
      { recall-id: new-recall-id }
      {
        initiator: tx-sender,
        device-model: device-model,
        severity: severity,
        reason: reason,
        affected-batch: affected-batch,
        status: status-active,
        initiated-at: block-height,
        completed-at: none,
        total-devices: u0,
        devices-replaced: u0
      }
    )
    (var-set recall-counter new-recall-id)
    (ok new-recall-id)
  )
)

;; Mark a device as affected by a recall
(define-public (mark-device-affected (device-id uint) (recall-id uint))
  (let
    (
      (device (unwrap! (map-get? devices { device-id: device-id }) err-not-found))
      (recall (unwrap! (map-get? recalls { recall-id: recall-id }) err-not-found))
    )
    (asserts! (is-eq (get status recall) status-active) err-recall-not-active)
    
    (map-set device-recalls
      { device-id: device-id, recall-id: recall-id }
      { affected: true }
    )
    
    (map-set recalls
      { recall-id: recall-id }
      (merge recall { total-devices: (+ (get total-devices recall) u1) })
    )
    (ok true)
  )
)

;; Notify a facility about a recall
(define-public (notify-facility (recall-id uint) (device-id uint))
  (let
    (
      (device (unwrap! (map-get? devices { device-id: device-id }) err-not-found))
      (recall (unwrap! (map-get? recalls { recall-id: recall-id }) err-not-found))
      (facility (get facility device))
      (new-notification-id (+ (var-get notification-counter) u1))
    )
    (asserts! (is-device-affected device-id recall-id) err-not-found)
    (asserts! (is-none (map-get? facility-recall-notifications 
                        { facility: facility, recall-id: recall-id })) 
              err-already-notified)
    
    (map-set facility-notifications
      { notification-id: new-notification-id }
      {
        recall-id: recall-id,
        facility: facility,
        device-id: device-id,
        notified-at: block-height,
        acknowledged: false,
        acknowledged-at: none
      }
    )
    
    (map-set facility-recall-notifications
      { facility: facility, recall-id: recall-id }
      { notification-id: new-notification-id }
    )
    
    (var-set notification-counter new-notification-id)
    (ok new-notification-id)
  )
)

;; Facility acknowledges receipt of recall notification
(define-public (acknowledge-recall (notification-id uint))
  (let
    (
      (notification (unwrap! (map-get? facility-notifications { notification-id: notification-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get facility notification)) err-unauthorized)
    (asserts! (not (get acknowledged notification)) err-already-exists)
    
    (map-set facility-notifications
      { notification-id: notification-id }
      (merge notification {
        acknowledged: true,
        acknowledged-at: (some block-height)
      })
    )
    (ok true)
  )
)

;; Request replacement device
(define-public (request-replacement (notification-id uint))
  (let
    (
      (notification (unwrap! (map-get? facility-notifications { notification-id: notification-id }) err-not-found))
      (new-replacement-id (+ (var-get replacement-counter) u1))
    )
    (asserts! (is-eq tx-sender (get facility notification)) err-unauthorized)
    (asserts! (get acknowledged notification) err-not-acknowledged)
    (asserts! (is-none (map-get? notification-replacements { notification-id: notification-id })) 
              err-replacement-exists)
    
    (map-set replacement-orders
      { replacement-id: new-replacement-id }
      {
        notification-id: notification-id,
        recall-id: (get recall-id notification),
        facility: (get facility notification),
        old-device-id: (get device-id notification),
        new-serial-number: none,
        status: replacement-requested,
        requested-at: block-height,
        shipped-at: none,
        completed-at: none,
        tracking-number: none
      }
    )
    
    (map-set notification-replacements
      { notification-id: notification-id }
      { replacement-id: new-replacement-id }
    )
    
    (var-set replacement-counter new-replacement-id)
    (ok new-replacement-id)
  )
)

;; Ship replacement device
(define-public (ship-replacement 
    (replacement-id uint)
    (new-serial-number (string-ascii 100))
    (tracking-number (string-ascii 100))
  )
  (let
    (
      (replacement (unwrap! (map-get? replacement-orders { replacement-id: replacement-id }) err-not-found))
    )
    (asserts! (is-eq (get status replacement) replacement-requested) err-invalid-status)
    (asserts! (> (len new-serial-number) u0) err-invalid-input)
    (asserts! (> (len tracking-number) u0) err-invalid-input)
    
    (map-set replacement-orders
      { replacement-id: replacement-id }
      (merge replacement {
        new-serial-number: (some new-serial-number),
        status: replacement-shipped,
        shipped-at: (some block-height),
        tracking-number: (some tracking-number)
      })
    )
    (ok true)
  )
)

;; Confirm replacement completion
(define-public (confirm-replacement (replacement-id uint))
  (let
    (
      (replacement (unwrap! (map-get? replacement-orders { replacement-id: replacement-id }) err-not-found))
      (recall (unwrap! (map-get? recalls { recall-id: (get recall-id replacement) }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get facility replacement)) err-unauthorized)
    (asserts! (is-eq (get status replacement) replacement-shipped) err-invalid-status)
    
    (map-set replacement-orders
      { replacement-id: replacement-id }
      (merge replacement {
        status: replacement-completed,
        completed-at: (some block-height)
      })
    )
    
    (map-set recalls
      { recall-id: (get recall-id replacement) }
      (merge recall { devices-replaced: (+ (get devices-replaced recall) u1) })
    )
    (ok true)
  )
)

;; Complete a recall
(define-public (complete-recall (recall-id uint))
  (let
    (
      (recall (unwrap! (map-get? recalls { recall-id: recall-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get initiator recall)) err-unauthorized)
    (asserts! (is-eq (get status recall) status-active) err-invalid-status)
    
    (map-set recalls
      { recall-id: recall-id }
      (merge recall {
        status: status-completed,
        completed-at: (some block-height)
      })
    )
    (ok true)
  )
)

;; Cancel a recall
(define-public (cancel-recall (recall-id uint))
  (let
    (
      (recall (unwrap! (map-get? recalls { recall-id: recall-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get initiator recall)) err-unauthorized)
    (asserts! (is-eq (get status recall) status-active) err-invalid-status)
    
    (map-set recalls
      { recall-id: recall-id }
      (merge recall {
        status: status-cancelled,
        completed-at: (some block-height)
      })
    )
    (ok true)
  )
)

;; Update recall status to in-progress
(define-public (update-recall-status (recall-id uint))
  (let
    (
      (recall (unwrap! (map-get? recalls { recall-id: recall-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get initiator recall)) err-unauthorized)
    (asserts! (is-eq (get status recall) status-active) err-invalid-status)
    (asserts! (> (get devices-replaced recall) u0) err-invalid-status)
    
    (map-set recalls
      { recall-id: recall-id }
      (merge recall { status: status-in-progress })
    )
    (ok true)
  )
)


;; title: recall-coordinator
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

