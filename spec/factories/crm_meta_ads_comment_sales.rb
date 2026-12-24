FactoryBot.define do
  factory :crm_meta_ads_comment_sale, class: 'Crm::MetaAdsCommentSale' do
    account
    care { association :crm_meta_ads_comment_care, account: account }
    conversation { association :conversation, account: account }
  end
end
