# First-run assistant (development)
 
- Unauthenticated first launch shows a short offline guide in the existing welcome screen.
- A school-issued account opens the existing school picker only when the Account V2 API is configured; personal sign-in and registration keep their original routes.
- Skip or select a route to record completion of this guide version locally. Returning users may reopen it without clearing their session. No personal data is stored by the guide.
- Notification and camera permissions are explained, never requested by the guide itself. Existing permission flows remain responsible for the actual request.
- Signed-in Settings offers read-only help. Closed staging still starts with its restricted sign-in and does not offer these actions.
- This is a deterministic guide, not the separate academic assistant or an AI service. No permission, membership, auth or production configuration is changed.
