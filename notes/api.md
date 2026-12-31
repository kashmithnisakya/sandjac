# api

The functions are untagged, so exojac refuses a request without the deployment's key (`403`). With
no `JAC_DEPLOY_KEY` set, no key is right and every request is refused.

## unread

exojac's decoder ignores a field it does not know. Here one is refused, so that a misspelled limit
is never taken for no limit.
