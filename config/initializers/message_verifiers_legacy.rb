# Fork (upgrade 4.20.3, #3617): links signed before the switch to JSON keep working in every verifier, not only Active Storage.
#
# Upstream #16861 switched signed messages from Marshal to JSON and gave only the Active Storage verifier a read-only
# fallback for the old format (`ActiveStorageLegacyMessageReader`, in active_storage.rb). The fork signs more links
# with `Rails.application.message_verifier`, and several of them are already in people's hands: the unsubscribe and
# tracking links of sent campaign emails (no expiry), the Meta Ads comment path (7 days), the public booking pages, the
# Instagram data deletion status and the tester selection. Without this, every one of them stops working on deploy.
#
# The same reader serves here. It never calls `Marshal.load` and only accepts plain data (integers, strings, symbols,
# arrays, hashes, booleans, nil); anything else is rejected and the verifier raises the same error it raises today.
# New messages are always written in JSON.
Rails.application.message_verifiers.rotate do |salt|
  { serializer: ActiveStorageLegacyMessageReader } unless salt.to_s == 'ActiveStorage'
end
