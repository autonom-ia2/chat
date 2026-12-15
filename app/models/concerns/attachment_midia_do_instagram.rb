# Instagram incoming media (#2113). Regular Direct photos and videos are served from our stored
# copy, since the Meta URL expires; the Meta URL goes along as `external_url`, the origin the
# Direct view reads to tell stickers (Giphy) apart. Stories keep the Meta URL: Meta forbids
# serving stored story media and asks for a placeholder once the story expires or is deleted.
# With the conversa_instagram key off, every Instagram attachment keeps the Meta URL.
module AttachmentMidiaDoInstagram
  INSTAGRAM_STORY_IMAGE_TYPES = %w[story_mention ig_story ig_story_reply].freeze

  private

  def instagram_media_urls(metadata)
    if instagram_story_media? || !account.feature_enabled?('conversa_instagram')
      metadata.merge(data_url: external_url, thumb_url: external_url)
    else
      external_url.present? ? metadata.merge(external_url: external_url) : metadata
    end
  end

  # A story mention is retyped to image/video after the download, so the message's image_type is
  # what still marks it as a story.
  def instagram_story_media?
    return true if %w[ig_story story_mention].include?(file_type)

    INSTAGRAM_STORY_IMAGE_TYPES.include?(message.content_attributes&.dig('image_type'))
  end
end
