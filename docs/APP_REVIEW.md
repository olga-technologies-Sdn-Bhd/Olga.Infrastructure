# Apple review sign-in

Only the existing, active, verified email identity for `olga.applereview@gmail.com` can use the fixed code. Core also checks the configured member ID. The code is a reusable credential. It does not establish who the reviewer is. Use a dedicated demo member with synthetic data, no administrative roles and no access to private customer content. Check what the member can actually see before enabling access. This feature does not create a separate data environment.

## Enable

1. Deploy Core with review access off. Sign up or sign in normally using the mailbox once, complete onboarding, and verify the demo member ID from the authenticated profile. Keep the Gmail credentials private.
2. In the Infrastructure repository, set a randomly generated eight-digit `APP_REVIEW_CODE` **secret** in the protected GitHub environment `dev` or `prd`. Keep leading zeros. Use separate credentials per environment. Never put the code in Terraform, build variables, tickets or logs.
3. Set the non-secret `APP_REVIEW_MEMBER_ID` variable in the matching **plan** environment (`dev-plan` or `prd-plan`). Leave it unset in environments where review access is disabled.
4. Run **Terraform - Validate, Plan, Apply** from `main` with `prd` for production, or from `develop` with `dev` for development. Review the plan summary and approve the deployment. On first enable or a member ID change, the protected apply job writes `app-review-code` to the existing environment vault before Terraform updates Core. Only Core receives the Key Vault reference and member ID.
5. Build the updated iOS app. Check the matching environment on a clean device. Older builds always use Microsoft email verification.

## Release checks

Run each command in its own repository's CI with dependencies restored.

| Repository | Command |
| --- | --- |
| Infrastructure | `terraform fmt -check -recursive && terraform init -backend=false -input=false && terraform validate -no-color` |
| Core | `dotnet test Olga.Core.slnx --configuration Release` |
| Mobile, under `olga-ui` | `npx --no-install tsc --noEmit && npm test -- --runInBand` |

Before submitting, check these cases on the release build.

- Only iOS sign-in with the exact review email requests `POST /v1/auth/challenge?app_review=true`. Normal challenges must omit `app_review_enabled`. An older Core deployment or a disabled flag should use Microsoft email verification.
- Confirm the review code is masked, no email is sent and no resend link appears. Reject a wrong code, accept the configured code and check sign-out and a second login. Verify the returned member ID matches the configured demo member. Core allows five failed guesses per minute per replica in addition to the interactive route limit.
- Test ordinary email sign-in and resend, sign-up, mobile verification, Google, Apple and session restoration with review access enabled and disabled. Verify Android still uses Microsoft email verification. The fixed code must never work for sign-up, changing a contact or proving ownership for account deletion.

In App Store Connect, put the review email in the username field and the eight-digit code in the password field. Use these review notes.

> Tap Sign in, then Continue with email. Enter the username above and tap Send code. Enter the eight digits from the password field. No mailbox access is needed.

## Rotate or disable

Keep access working throughout review. To rotate the code, replace the protected GitHub secret. To rotate or restore a missing vault secret, start a fresh **Terraform - Validate, Plan, Apply** run with **Rotate or restore the App Review code** selected. The protected job can write the secret even when the plan has no infrastructure changes. For production, the equivalent command is `gh workflow run terraform-validate-plan-apply.yml --ref main -f environment=prd -f sync_app_review_code=true`. Verify every Core replica has picked up the new version and update App Store Connect. A later Terraform failure does not undo a successful vault write.

To disable review access, remove the plan variable and apply a new plan with the rotation option unchecked. The updated iOS app then uses normal email verification. Disabling the feature does not disable the mailbox or the member.

After rollout, Core rejects review tickets and sessions tied to the previous configuration. NLP checks the shared session table independently. For immediate cross-service revocation, have the database operator revoke outstanding sessions in an audited transaction, restricted to the demo member ID in `iam.auth_session` and `identity_provider = 'APP_REVIEW'`. Otherwise they remain valid in NLP until revoked or expired. Use a fresh secret when re-enabling.
