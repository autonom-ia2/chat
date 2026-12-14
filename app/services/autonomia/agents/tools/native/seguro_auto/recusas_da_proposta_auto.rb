# AS RECUSAS DA PROPOSTA DO SEGURO AUTO JUSTOS (#3273, T14; fora da `gerar_proposta_seguro_auto` só pelo tamanho, na
# correção 1). Incluído na instância da ferramenta (usa `recusar` do `Native::Base`, `conversa` da
# `LeituraDaCotacaoAuto` e o slug da classe). Recusa por código literal, uma chamada por motivo, cada uma no seu método
# (o id da saída é `recusas_da_proposta_auto.rb#<método>#1`). Nenhuma chega à Justos. O texto ao modelo nunca leva dado
# pessoal nem comissão.
module Autonomia::Agents::Tools::Native::SeguroAuto::RecusasDaPropostaAuto
  SeguroAuto = Autonomia::Agents::Tools::Native::SeguroAuto

  TEXTO_RESUMO = 'O cliente ainda não confirmou o resumo, e nada foi enviado à Justos. Mande o resumo da proposta ' \
                 '(plano, parcelas com o total, início e e-mail) e chame de novo só depois do "sim" dele.'.freeze
  TEXTO_PARCELAS = 'Este plano não parcela nesse número de vezes, e nada foi enviado à Justos. Diga ao cliente o máximo ' \
                   'de parcelas (`max_parcelas`) e pergunte de novo.'.freeze
  TEXTO_CONTATO = 'O dado da proposta em `faltando` não veio ou veio fora da forma (e-mail com @ e sem espaço, telefone ' \
                  'com DDD, início hoje ou depois em AAAA-MM-DD), e nada foi enviado à Justos. Peça só esse dado ao ' \
                  'cliente e mande o resumo de novo.'.freeze
  TEXTO_CI = 'Esta proposta é de renovação, e a Justos pede o código CI da apólice atual, que a cotação não tem. Nada foi ' \
             'enviado à Justos. Peça a apólice atual (foto ou PDF) para tirar o código CI; com ele, cote de novo com ' \
             '`codigo_ci` e `manter_plano`.'.freeze
  TEXTO_JA_GERADA = 'A proposta deste carro já foi gerada, e a Justos não troca nem cancela proposta pela API: nada foi ' \
                    'enviado de novo. Não chame de novo. Diga ao cliente em uma frase que a equipe vai ajustar com ele e ' \
                    'passe a conversa para a equipe. A nota para a equipe já foi deixada.'.freeze
  TEXTO_EM_ANDAMENTO = 'Outra chamada está gerando a proposta deste carro agora, e nada foi enviado de novo. Diga ao ' \
                       'cliente em uma frase que a proposta está saindo; na próxima mensagem dele, chame de novo com os ' \
                       'mesmos dados.'.freeze

  private

  def sem_resumo_confirmado
    recusar('resumo_nao_confirmado', TEXTO_RESUMO)
  end

  def parcelas_fora_da_faixa(maximo)
    recusar('parcelas_invalidas', JSON.generate({ instrucao: TEXTO_PARCELAS, faltando: ['parcelas'], max_parcelas: maximo }),
            faltando: ['parcelas'])
  end

  def contato_invalido(faltando)
    recusar('dados_da_cotacao_auto', JSON.generate({ instrucao: TEXTO_CONTATO, faltando: faltando }), faltando: faltando)
  end

  def sem_codigo_ci
    recusar('falta_codigo_ci', TEXTO_CI, faltando: ['codigo_ci'])
  end

  def ja_gerada(com_proposta)
    SeguroAuto::PropostaNoMesmoCarro.avisar_equipe(conversation: conversa, com_proposta: com_proposta)
    recusar('proposta_ja_gerada', TEXTO_JA_GERADA)
  end

  # A proposta incerta (o convert sem resposta certa, ou a reserva ou o convert que parou no meio há mais de `EM_CURSO`):
  # nunca outro convert; a nota é a mesma do convert que falhou (a chave).
  def convert_ja_tentado(com_proposta)
    SeguroAuto::FalhasDoAuto.avisar_proposta_incerta(acao: self.class.slug, conversation: conversa, cotacao_id: com_proposta.id)
    recusar('proposta_auto_incerta', SeguroAuto::FalhasDoAuto::TEXTO_PROPOSTA_INCERTA)
  end

  def em_andamento
    recusar('proposta_auto_em_andamento', TEXTO_EM_ANDAMENTO)
  end
end
