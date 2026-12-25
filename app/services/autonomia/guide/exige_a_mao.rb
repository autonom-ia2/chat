# O que só a mão da pessoa faz (#4085): escolher um arquivo no aparelho, digitar uma senha, entrar na conta dela no provedor,
# falar no microfone. O Guia leva até o ponto exato da tela e continua depois. Tudo o mais que ela pode fazer na plataforma, ele
# faz por ela.
#
# A chave é a resposta que diz onde (autonomia.guide.by_hand.*).
module Autonomia::Guide::ExigeAMao
  ACOES = {
    # O endereço do arquivo vale um minuto: na conversa, a pessoa tocaria num link vencido.
    'GET relacionamentos/seguros/:id/pdf' => 'seguro_pdf',
    'GET autonomia/agents/:agent_id/sources/:source_id/file' => 'agent_source_file',
    'POST relacionamentos/seguros/:id/pdf' => 'seguro_pdf',
    'POST relacionamentos/seguros/:id/pdf/leitura' => 'seguro_pdf',
    'POST relacionamentos/trazer/seguros/leituras' => 'seguros_por_pdf',
    'POST relacionamentos/trazer/leituras' => 'planilha',
    'POST contacts/import' => 'planilha',
    'POST contact_imports' => 'planilha',
    'POST campaign_imports' => 'planilha_da_campanha',
    'POST autonomia/agents/:agent_id/acesso_da_seguradora' => 'acesso_da_seguradora',
    'POST autonomia/insurance/connection' => 'acesso_da_cotacao',
    'POST whatsapp/authorization' => 'login_no_provedor',
    'POST callbacks/facebook_pages' => 'login_no_provedor',
    'POST callbacks/register_facebook_page' => 'login_no_provedor',
    'POST callbacks/reauthorize_page' => 'login_no_provedor',
    'POST crm/meta_ads_connection/facebook_login' => 'login_no_provedor',
    'POST integrations/slack' => 'login_no_provedor',
    'POST whatsapp_calls/initiate' => 'microfone',
    'POST whatsapp_calls/:id/accept' => 'microfone'
  }.freeze
end
