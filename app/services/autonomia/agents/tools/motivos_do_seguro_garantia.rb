# Os motivos de recusa das ferramentas do Seguro Garantia (#3967), fora de `Tools::Recusa` só pelo tamanho, como os do Seguro
# Viagem e do Seguro Auto. As falhas comuns (`acesso_recusado`, `indisponivel`, `pedido_invalido`, `turno_superado`) são as do
# Seguro Viagem e não se repetem aqui.
module Autonomia::Agents::Tools::MotivosDoSeguroGarantia
  MOTIVOS = {
    # #4019: a consulta de quem pede a garantia (BrasilAPI, OpenCNPJ) fora do ar; não é a Akad.
    'consulta_de_cnpj_indisponivel' => 'a consulta do CNPJ de quem pede a garantia não respondeu (não é a seguradora); o agente ' \
                                       'tenta uma vez e passa a conversa para a equipe',
    'garantia_sem_conversa' => 'não há conversa para receber a garantia (Testar, Copiloto, playground)',
    'edital_nao_veio' => 'o cliente ainda não mandou nenhum PDF nesta conversa; o modelo pede o arquivo ou o link',
    'link_sem_edital' => 'o link não é do PNCP, ou a licitação não existe lá; o modelo pede o PDF',
    'edital_ilegivel' => 'o arquivo tem senha, está quebrado, é grande demais ou é um escaneado longo; o modelo pede só as páginas da garantia',
    'leitura_indisponivel' => 'a leitura do documento falhou agora (fonte, chave de IA ou teto do dia); o modelo pede o valor e o prazo',
    'dados_da_garantia' => 'falta dado para conferir a empresa, cotar a garantia ou montar o caso para a equipe, ou ele veio fora do ' \
                           'formato; o modelo pede só isso',
    'cpf_no_lugar_do_cnpj' => 'veio um CPF no lugar do CNPJ da empresa: o seguro garantia é só para empresa; o modelo pergunta pela empresa',
    'cnpj_de_quem_pede' => 'o CNPJ dado como o da empresa é de um órgão público, que costuma ser quem pede; nada foi feito e o modelo confere',
    'acrescimo_com_a_equipe' => 'o acréscimo do processo passa dos 30% que a seguradora faz; nada foi cotado e a equipe continua',
    'contrato_ja_comecou' => 'a garantia é de um contrato que começou há mais de dois meses; nada foi cotado e a equipe continua',
    'empresas_demais' => 'a conversa já consultou três empresas diferentes; o modelo passa o resto para a equipe',
    'empresa_com_a_equipe' => 'a empresa não está liberada na seguradora, ou ainda está em análise; nada foi cotado e a equipe continua',
    'valor_com_a_equipe' => 'o valor passa do teto ou do que a empresa tem liberado na seguradora; nada foi cotado e a equipe continua',
    'multa_com_a_equipe' => 'contrato entre empresas que exige cobertura de multas, que a cotação não inclui; nada foi cotado e a equipe continua',
    'deposito_acima_do_teto' => 'o depósito informado passa do máximo deste recurso; nada foi cotado e o modelo confere com o cliente',
    'quem_pede_nao_encontrado' => 'o CNPJ ou o endereço de quem pede a garantia não foi achado; nada foi cotado e o modelo pede para conferir',
    'quem_pede_nao_aceito' => 'a seguradora não cota para quem pede a garantia; nada foi cotado e a equipe continua',
    'garantia_em_andamento' => 'outra chamada está cotando este mesmo pedido agora; nada foi repetido',
    'garantia_em_analise' => 'a seguradora pôs uma análise na cotação e o preço não é firme; a equipe continua',
    # As recusas de `emitir_seguro_garantia`; em todas, nada foi emitido, menos na `emissao_incerta`, em que pode ter saído.
    'sem_cotacao_de_garantia' => 'a conversa ainda não tem cotação de garantia deste agente; o modelo cota primeiro',
    'minuta_nao_entregue' => 'o cliente ainda não recebeu a minuta desta cotação; nada foi emitido',
    'emissao_sem_confirmacao' => 'o modelo pediu a emissão sem o sim do cliente ao resumo, ou com um sim de antes da minuta; nada foi emitido',
    'dados_da_emissao' => 'a emissão veio sem um e-mail válido ou com um número de parcelas que a cotação não tem; nada foi emitido',
    'emissao_com_a_equipe' => 'a emissão depende da equipe (contragarantia, pessoa, exigência, número trocado ou outra conversa); nada emitido agora',
    'cotacao_de_garantia_vencida' => 'a cotação venceu ou o preço mudou na seguradora; nada foi emitido e o modelo cota de novo',
    'emissao_em_andamento' => 'outra chamada está emitindo esta garantia agora; nada foi repetido',
    'emissao_incerta' => 'a seguradora não confirmou a emissão, e ela pode ter saído; nada é repetido e a equipe confere',
    'emissao_recusada' => 'a seguradora recusou a emissão depois do sim do cliente; nada foi emitido e a equipe confere',
    'emissao_turno_de_evento' => 'o turno foi acionado por um aviso do sistema (o lembrete de vencimento), e não emite; nada foi emitido'
  }.freeze
end
