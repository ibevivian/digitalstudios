;; Music Studio Collaboration Contract
;; This contract manages music projects and collaborator access in digital studios on Stacks

;; Constants
(define-constant ERR-NOT-PRODUCER (err u100))
(define-constant ERR-TRACK-NOT-FOUND (err u101))
(define-constant ERR-INVALID-ROLE (err u102))
(define-constant ERR-PROJECT-EXISTS (err u103))
(define-constant ERR-SESSION-EXPIRED (err u104))
(define-constant ERR-INVALID-SESSION-TIME (err u105))
(define-constant ERR-INVALID-INPUT (err u106))
(define-constant ERR-INVALID-TRACK-ID (err u107))
(define-constant ERR-INVALID-AUDIO-DATA (err u108))
(define-constant ERR-INVALID-GENRE (err u109))

;; Studio role constants
(define-constant ROLE-LISTENER "listener")
(define-constant ROLE-MUSICIAN "musician")
(define-constant ROLE-PRODUCER "producer")
(define-constant ROLE-NONE "none")

;; Studio activity constants
(define-constant ACTIVITY-LISTEN "listen")
(define-constant ACTIVITY-RECORD "record")
(define-constant ACTIVITY-MIX "mix")
(define-constant ACTIVITY-DELETE "delete")
(define-constant ACTIVITY-COLLABORATE "collaborate")
(define-constant ACTIVITY-REMOVE "remove")
(define-constant ACTIVITY-RELEASE-REQ "release-req")

;; Data structures

;; Music project storage
(define-map music-projects
  { studio-owner: principal, track-id: (string-ascii 36) }
  { 
    audio-data: (string-ascii 1024),
    genre-type: (string-ascii 64),
    is-demo: bool,
    recorded-at: uint,
    last-mixed: uint
  }
)

;; Collaborator studio access
(define-map studio-access
  { studio-owner: principal, track-id: (string-ascii 36), collaborator: principal }
  {
    studio-role: (string-ascii 10),
    session-end: uint,
    removable: bool
  }
)

;; Studio session logs
(define-map session-logs
  { studio-owner: principal, track-id: (string-ascii 36), session-time: uint }
  {
    collaborator: principal,
    studio-activity: (string-ascii 10)
  }
)

;; Studio owner settings
(define-map studio-settings
  { owner: principal }
  {
    default-role: (string-ascii 10),
    log-sessions: bool,
    demo-by-default: bool
  }
)

;; Private functions

;; Validate studio role
(define-private (is-valid-studio-role (studio-role (string-ascii 10)))
  (or 
    (is-eq studio-role ROLE-LISTENER)
    (is-eq studio-role ROLE-MUSICIAN)
    (is-eq studio-role ROLE-PRODUCER)
    (is-eq studio-role ROLE-NONE)
  )
)

;; Validate track ID
(define-private (is-valid-track-id (track-id (string-ascii 36)))
  (> (len track-id) u0)
)

;; Check studio access rights
(define-private (has-studio-access (owner principal) (track-id (string-ascii 36)) (collaborator principal) (required-role (string-ascii 10)))
  (let (
    (access-data (map-get? studio-access { studio-owner: owner, track-id: track-id, collaborator: collaborator }))
    (is-owner (is-eq owner collaborator))
  )
    (if is-owner
      true
      (if (is-none access-data)
        false
        (let (
          (role (get studio-role (unwrap-panic access-data)))
          (session-end (get session-end (unwrap-panic access-data)))
          (current-height block-height)
        )
          (and
            (or (is-eq role ROLE-PRODUCER) (is-eq role required-role))
            (or (is-eq session-end u0) (> session-end current-height))
          )
        )
      )
    )
  )
)

;; Log studio session
(define-private (log-studio-session (owner principal) (track-id (string-ascii 36)) (collaborator principal) (studio-activity (string-ascii 10)))
  (let (
    (settings (default-to 
                    { default-role: ROLE-NONE, log-sessions: true, demo-by-default: false } 
                    (map-get? studio-settings { owner: owner })))
    (should-log (get log-sessions settings))
  )
    (if should-log
      (map-set session-logs 
        { studio-owner: owner, track-id: track-id, session-time: block-height }
        { collaborator: collaborator, studio-activity: studio-activity }
      )
      true
    )
  )
)

;; Public functions

;; Setup studio settings
(define-public (setup-studio-settings (default-role (string-ascii 10)) (log-sessions bool) (demo-by-default bool))
  (let (
    (producer tx-sender)
    (existing-settings (map-get? studio-settings { owner: producer }))
  )
    (asserts! (is-valid-studio-role default-role) ERR-INVALID-ROLE)
    
    (map-set studio-settings
      { owner: producer }
      { 
        default-role: default-role,
        log-sessions: log-sessions,
        demo-by-default: demo-by-default
      }
    )
    (ok true)
  )
)

;; Record music track
(define-public (record-music-track (track-id (string-ascii 36)) (audio-data (string-ascii 1024)) (genre-type (string-ascii 64)) (is-demo bool))
  (let (
    (producer tx-sender)
    (valid-track-id (is-valid-track-id track-id))
    (valid-audio (> (len audio-data) u0))
    (valid-genre (> (len genre-type) u0))
  )
    (asserts! valid-track-id ERR-INVALID-TRACK-ID)
    (asserts! valid-audio ERR-INVALID-AUDIO-DATA)
    (asserts! valid-genre ERR-INVALID-GENRE)
    
    (let (
      (existing-track (map-get? music-projects { studio-owner: producer, track-id: track-id }))
      (settings (default-to 
                      { default-role: ROLE-NONE, log-sessions: true, demo-by-default: false } 
                      (map-get? studio-settings { owner: producer })))
      (should-be-demo (if is-demo is-demo (get demo-by-default settings)))
    )
      (if (is-some existing-track)
        (begin
          (map-set music-projects
            { studio-owner: producer, track-id: track-id }
            { 
              audio-data: audio-data,
              genre-type: genre-type,
              is-demo: should-be-demo,
              recorded-at: (get recorded-at (unwrap-panic existing-track)),
              last-mixed: block-height
            }
          )
          (log-studio-session producer track-id producer ACTIVITY-MIX)
          (ok true)
        )
        (begin
          (map-set music-projects
            { studio-owner: producer, track-id: track-id }
            { 
              audio-data: audio-data,
              genre-type: genre-type,
              is-demo: should-be-demo,
              recorded-at: block-height,
              last-mixed: block-height
            }
          )
          (log-studio-session producer track-id producer ACTIVITY-RECORD)
          (ok true)
        )
      )
    )
  )
)

;; Listen to music track
(define-public (listen-to-track (studio-owner principal) (track-id (string-ascii 36)))
  (let (
    (collaborator tx-sender)
    (valid-track-id (is-valid-track-id track-id))
  )
    (asserts! valid-track-id ERR-INVALID-TRACK-ID)
    
    (let (
      (music-track (map-get? music-projects { studio-owner: studio-owner, track-id: track-id }))
    )
      (asserts! (is-some music-track) ERR-TRACK-NOT-FOUND)
      (asserts! (has-studio-access studio-owner track-id collaborator ROLE-LISTENER) ERR-NOT-PRODUCER)
      
      (log-studio-session studio-owner track-id collaborator ACTIVITY-LISTEN)
      (ok (unwrap-panic music-track))
    )
  )
)

;; Delete music track
(define-public (delete-music-track (track-id (string-ascii 36)))
  (let (
    (producer tx-sender)
    (valid-track-id (is-valid-track-id track-id))
  )
    (asserts! valid-track-id ERR-INVALID-TRACK-ID)
    
    (let (
      (music-track (map-get? music-projects { studio-owner: producer, track-id: track-id }))
    )
      (asserts! (is-some music-track) ERR-TRACK-NOT-FOUND)
      
      (map-delete music-projects { studio-owner: producer, track-id: track-id })
      (log-studio-session producer track-id producer ACTIVITY-DELETE)
      (ok true)
    )
  )
)

;; Check collaborator status
(define-public (check-collaborator-status (studio-owner principal) (track-id (string-ascii 36)) (collaborator principal))
  (let (
    (caller tx-sender)
    (valid-track-id (is-valid-track-id track-id))
  )
    (asserts! valid-track-id ERR-INVALID-TRACK-ID)
    
    (let (
      (access-data (map-get? studio-access { studio-owner: studio-owner, track-id: track-id, collaborator: collaborator }))
    )
      (asserts! (or (is-eq caller studio-owner) (is-eq caller collaborator)) ERR-NOT-PRODUCER)
      
      (ok (if (is-some access-data)
           (let (
             (access (unwrap-panic access-data))
             (current-height block-height)
             (session-end (get session-end access))
             (is-expired (and (> session-end u0) (>= current-height session-end)))
           )
             (if is-expired
               { has-access: false, access-info: access }
               { has-access: true, access-info: access }
             )
           )
           { has-access: false, access-info: 
             {
               studio-role: ROLE-NONE,
               session-end: u0,
               removable: false
             }
           }
         ))
    )
  )
)

;; Get studio session history
(define-public (get-session-history (track-id (string-ascii 36)) (start-block uint) (end-block uint))
  (let (
    (producer tx-sender)
    (valid-track-id (is-valid-track-id track-id))
    (valid-range (>= end-block start-block))
  )
    (asserts! valid-track-id ERR-INVALID-TRACK-ID)
    (asserts! valid-range ERR-INVALID-SESSION-TIME)
    
    (let (
      (music-track (map-get? music-projects { studio-owner: producer, track-id: track-id }))
    )
      (asserts! (is-some music-track) ERR-NOT-PRODUCER)
      (ok { studio-owner: producer, track-id: track-id, start-block: start-block, end-block: end-block })
    )
  )
)

;; Get studio settings
(define-public (get-studio-settings)
  (let (
    (producer tx-sender)
    (settings (map-get? studio-settings { owner: producer }))
  )
    (if (is-some settings)
      (ok (unwrap-panic settings))
      (ok { default-role: ROLE-NONE, log-sessions: true, demo-by-default: false })
    )
  )
)

;; Update studio settings
(define-public (update-studio-settings (default-role (string-ascii 10)) (log-sessions bool) (demo-by-default bool))
  (let (
    (producer tx-sender)
    (valid-role (is-valid-studio-role default-role))
  )
    (asserts! valid-role ERR-INVALID-ROLE)
    
    (let (
      (existing-settings (map-get? studio-settings { owner: producer }))
    )  
      (asserts! (is-some existing-settings) ERR-TRACK-NOT-FOUND)
      
      (map-set studio-settings
        { owner: producer }
        { 
          default-role: default-role,
          log-sessions: log-sessions,
          demo-by-default: demo-by-default
        }
      )
      
      (ok true)
    )
  )
)