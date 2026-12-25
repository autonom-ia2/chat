# O que um app conectado pelo MCP não faz por ninguém, só a tela (`Mcp::Plataforma::Acoes`). O Guia faz tudo isto quando a
# pessoa pede (Rodrigo, 25/12/2026, #4085); a lista dele é a `ExigeAMao`. Cada módulo guarda a própria ao lado do código que
# ela protege, com o motivo; aqui elas se juntam.
module Autonomia::Guide::SoNaTelaDosModulos
  ACOES = {
    # #1586: o aceite do dono para o sistema criar modelos da Meta vale pelo texto exato do aviso que a tela mostra.
    'POST whatsapp_template_consent' => 'whatsapp_template_consent',
    # #2096: excluir o contato e excluir de vez, com a confirmação digitada.
    'DELETE contacts/:id' => 'contact_delete',
    'POST crm/cards/permanent_delete' => 'crm_permanent_delete',
    'POST crm/pipelines/:id/permanent_delete' => 'crm_permanent_delete',
    'POST crm/contacts/:contact_id/permanent_delete' => 'crm_permanent_delete'
  }.merge(
    # #2894: apagar as pessoas marcadas na Lista de Relacionamentos é excluir contato, em lote.
    ::Relacionamentos::Apagar::SO_NA_TELA_DOS_APPS,
    # #2858 F7: o Experimente da vitrine de ferramentas prontas e a leitura do pedido dele.
    ::Autonomia::FerramentasProntas::SO_NA_TELA_DOS_APPS,
    # #2897: guardar e tirar o PDF de um seguro é envio de arquivo, e o link do PDF é assinado.
    ::Carteira::Pdf::SO_NA_TELA_DOS_APPS,
    ::Autonomia::Agents::SourceFile::SO_NA_TELA_DOS_APPS,
    # #2899 (E6.5 e E6.6): ler e guardar o seguro de outra corretora, apagá-lo, escrever o seguro em palavras simples
    # (chamada paga) e mandá-lo ao cliente.
    ::Carteira::DeFora::SO_NA_TELA_DOS_APPS,
    # #4148: quem recebe a conversa resolve, na faixa dela, por que o agente passou a pergunta sobre o seguro.
    ::Carteira::ComAEquipe::SO_NA_TELA_DOS_APPS,
    ::Carteira::Palavras::SO_NA_TELA_DOS_APPS,
    # #4145: mandar ao cliente o link dos seguros dele, e cancelar.
    ::Carteira::MeusSeguros::SO_NA_TELA_DOS_APPS,
    # #2900 (E7): buscar os seguros no Agger, buscar de novo e ligar a busca de todo dia (que passa a gravar sozinha).
    ::Carteira::Conector::SO_NA_TELA_DOS_APPS,
    # #2901 (E8): mandar a proposta de renovação ao cliente é o clique de "Enviar" no card.
    ::Carteira::Cotacao::SO_NA_TELA_DOS_APPS,
    # #3211: o login do corretor na seguradora do agente contratado (a senha não passa pela conversa do Guia).
    ::Autonomia::Agents::AcessoDaSeguradora::SO_NA_TELA_DOS_APPS,
    # #3719 PR 2: aceitar e parar a cobrança do agente contratado é dinheiro da conta, só na janela da tela.
    ::Autonomia::PlanosDeAgente::Cobranca::SO_NA_TELA_DOS_APPS
  ).freeze

  # Nem entram no catálogo dos apps: a busca dentro da conversa, as telas da ligação, o plano da conta e a conferência do site.
  FORA_DOS_APPS = [*::SearchService::MensagensDaConversa::FORA_DOS_APPS, *::Autonomia::Guide::LigacoesWaha::ACOES,
                   *::Autonomia::PlanosDeAgente::Cobranca::FORA_DOS_APPS, *::Widget::ConferenciaDoSite::FORA_DOS_APPS].freeze
end
