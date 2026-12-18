# Real cross-connection lock tests cannot use transactional fixtures. Clean only
# auxiliary records created by these examples; never run their queued callbacks.
# InstallationConfig is cleaned for every non-transactional example in installation_config_sem_transacao.rb.
RSpec.configure do |config|
  config.around(:each, :relationships_committed_fixtures) do |example|
    blob_ids = ActiveStorage::Blob.ids
    begin
      example.run
    ensure
      ActiveStorage::Blob.where.not(id: blob_ids).where.missing(:attachments).find_each(&:purge)
    end
  end
end
