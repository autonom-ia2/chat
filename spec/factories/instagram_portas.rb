FactoryBot.define do
  factory :instagram_porta, class: 'Instagram::Porta' do
    account
    inbox { create(:channel_instagram, account: account).inbox }
    tipo { 'perguntas' }

    trait :link do
      tipo { 'link' }
      ligada { true }
      mensagem { 'Oi! Que bom que você veio pelo nosso link.' }
    end

    trait :anuncio do
      tipo { 'anuncio' }
      sequence(:ad_id) { |n| "12020000000#{n}" }
      mensagem { 'Oi! Vi que você veio pelo anúncio.' }
    end
  end
end
