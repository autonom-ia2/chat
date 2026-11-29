# Os motivos de recusa das ferramentas do Seguro Auto Justos (#3273), fora de `Tools::Recusa` só pelo tamanho, como os
# do Seguro Viagem: o catálogo continua um só (`Recusa::MOTIVOS` junta este). As falhas comuns (`acesso_recusado`,
# `indisponivel`, `pedido_invalido`, `turno_superado`) são as mesmas do Seguro Viagem e não se repetem aqui: o `merge`
# sobrescreveria a frase delas em silêncio.
module Autonomia::Agents::Tools::MotivosDoSeguroAuto
  MOTIVOS = {
    # As recusas de `cotar_seguro_auto`; em todas, nada foi cotado na Justos.
    'cotacao_auto_sem_conversa' => 'não há conversa para receber a cotação de auto (Testar, Copiloto, playground)',
    'dados_da_cotacao_auto' => 'falta dado para cotar o seguro auto, ou ele veio fora do formato; o modelo pede só o que faltou',
    'versao_fipe' => 'a placa tem mais de uma versão FIPE e o cliente ainda não escolheu a dele; o modelo mostra a lista',
    'zero_km' => 'o carro é do ano atual ou do próximo e o cliente ainda não disse se é 0 km',
    'seguradora_anterior' => 'a renovação veio sem a seguradora anterior da lista da Justos; o modelo escolhe na lista devolvida',
    'dados_do_segurado' => 'a Justos não achou pelo CPF o nome, o nascimento ou o sexo do segurado ou do condutor principal; ' \
                           'o modelo pede só o que faltou',
    'fora_do_perfil' => 'o carro ou o uso está fora do perfil da Justos (FIPE, idade, aplicativo, modificação e afins); nota à equipe',
    'veiculo_nao_encontrado' => 'a Justos não achou o carro pela placa ou pelo chassi informado; o modelo pede para conferir',
    'veiculo_sem_fipe' => 'a Justos achou o carro, mas sem versão FIPE com preço ou sem o ano do modelo; nada foi cotado e o ' \
                          'agente passa a conversa',
    'veiculo_modificado' => 'a Justos recusou a cotação porque o carro tem modificação; nota à equipe e o agente passa a conversa',
    # As recusas de `simular_seguro_auto`, `escolher_plano_seguro_auto` e `gerar_proposta_seguro_auto`, que leem a
    # última cotação de auto deste agente na conversa.
    'sem_cotacao_auto' => 'a conversa ainda não tem cotação de auto deste agente; o modelo cota primeiro',
    'plano_auto_inexistente' => 'o modelo pediu uma chave de plano que a última cotação de auto da conversa não tem',
    'cotacao_auto_vencida' => 'a cotação de auto da conversa passou da validade da Justos; o modelo cota de novo',
    # As recusas de `gerar_proposta_seguro_auto`; em todas, nenhuma proposta foi enviada à Justos, menos na
    # `proposta_auto_incerta`, em que ela pode ter saído.
    'parcelas_invalidas' => 'o número de parcelas da proposta está fora do que o plano aceita',
    'falta_codigo_ci' => 'a proposta de renovação veio sem o código CI da apólice anterior; o modelo pede a apólice',
    'resumo_nao_confirmado' => 'o modelo pediu a proposta sem o cliente ter confirmado o resumo; nada foi enviado à Justos',
    'proposta_ja_gerada' => 'a proposta desta cotação já foi gerada com outros dados; a Justos não cancela pela API e a equipe confere',
    'proposta_recusada' => 'a Justos recusou a proposta depois do resumo confirmado; nada foi emitido e a equipe confere',
    'proposta_auto_incerta' => 'o convert da proposta falhou sem resposta certa da Justos (rede, tempo ou 5xx); a proposta ' \
                               'pode ter saído, nada foi repetido e a equipe confere no portal',
    'proposta_ativa_na_justos' => 'a Justos já tem proposta ativa para este carro, feita por outro caminho; nada foi criado e só ' \
                                  'a equipe cancela a outra pelo portal',
    'versao_fipe_nao_confere' => 'a Justos disse no convert que a versão FIPE escolhida não confere com a placa (a primeira ' \
                                 'vez neste carro); nada foi criado e o modelo mostra as versões e cota de novo',
    'email_de_outro_cpf' => 'a Justos disse no convert que o e-mail já é de um usuário com outro CPF; nada foi criado e o ' \
                            'modelo pede outro e-mail do próprio segurado',
    'proposta_auto_sem_registro' => 'a Justos aceitou a proposta, mas o banco falhou ao registrá-la aqui; nada foi repetido ' \
                                    'e a equipe pega o link no portal',
    'proposta_auto_em_andamento' => 'outra chamada está gerando a proposta deste carro agora (reserva ou convert em curso, ou a ' \
                                    'espera pela trava passou do tempo); nada foi enviado e nenhum plano foi trocado'
  }.freeze
end
