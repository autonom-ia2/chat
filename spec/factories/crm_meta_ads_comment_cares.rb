FactoryBot.define do
  factory :crm_meta_ads_comment_care, class: 'Crm::MetaAdsCommentCare' do
    account
    target_kind { 'post' }
    sequence(:target_id) { |n| "1790000000#{n}" }
    network { 'instagram' }
    status { 'on' }
    offer { { 'offer' => 'Projeto de decoração', 'price' => 'a partir de R$ 490', 'how' => 'orçamento pelo WhatsApp' } }
    message { 'Oi! O projeto de decoração sai a partir de R$ 490. Quer um orçamento?' }
    phrases { ['Te chamei no privado 😊', 'Te mandei os detalhes no privado!', 'Olha o seu privado 💬'] }
    price_reply { 'A partir de R$ 490 😊 Te mandei os detalhes no privado.' }
    started_at { Time.current }

    trait :so_quem_segue do
      delivery { 'followers' }
      path_texts do
        { 'opening' => 'Oi! Quer receber?', 'opening_button' => 'Quero receber', 'ask' => 'Falta só um passo: siga o nosso perfil.',
          'ask_button' => 'Já sigo', 'not_yet' => 'Ainda não vi você entre os seguidores.' }
      end
    end
  end
end
