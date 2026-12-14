/* global axios */
import ApiClient from '../ApiClient';

// #3211 (Tarefa 21) — os agentes prontos que a pessoa contrata (Api::V1::Accounts::Autonomia::ContratadosController,
// Agents::ContratadoController e Agents::AcessoDaSeguradoraController). Sem a flag da conta (ou sem as consultas
// prontas), `lista` vem vazia; GET pede autonomia_view, escrita pede autonomia_manage; o POST do acesso, só administrador.
//   lista          -> { modelos: ['seguro_viagem_universal'] }
//   contratar      -> 201 o agente (com `contratado`) | 422 { error, code, campo }
//   salvarDados    -> 200 o agente | 404 | 422 { error, code, campo }  (`campo` nulo = erro do formulário todo)
//   acesso         -> { seguradora, login_dica, estado, motivo, conferido_em } ou { estado: 'nao_conferido' }
//   conferirAcesso -> 200 o mesmo (também com o login recusado) | 422 { error, code: 'acesso_incompleto' | 'indisponivel', campo }
//                     Os campos são os do fornecedor do modelo e vão como vieram: { login, senha } na Universal;
//                     { broker_id, cnpj, comissao_percentual } na Justos (#3273).
//   salvarComissao -> #3273: 200 o acesso com `comissao_percentual` | 422 { code: 'comissao_fora_da_faixa' |
//                     'acesso_pendente' | 'indisponivel', campo }. Só administrador; não chama o fornecedor.
//   plano          -> #3719: { payload: o plano da faixa, pode_mudar, quem_resolve, janelas: { aceitar, parar } }
//   aceitar/parar  -> #3719: 200 o mesmo | 409 aviso_mudou (com `payload` novo) | 403 somente_administrador |
//                     422 liberado | nada_a_parar. `versao` é a da janela que a tela mostrou. Só administrador.
// O servidor nunca devolve login nem senha, só `login_dica`. Este módulo também não guarda nada: a senha passa pelo
// corpo do POST e não fica em propriedade nenhuma.
const CAMPOS_DA_CORRETORA = {
  nomeAgente: 'nome_agente',
  nomeCorretora: 'nome_corretora',
  sobreCorretora: 'sobre_corretora',
  // #3505: os 7 dias da equipe no formato do `working_hours` da caixa (utils/horarioDaEquipe).
  horarioEquipe: 'horario_equipe',
  // #3505: o jeito de atender ('consultivo' ou 'objetivo', constants/contratados).
  comportamento: 'comportamento',
  // #3505: os ids das perguntas que a corretora ligou (Contratados::Perguntas).
  perguntas: 'perguntas',
};

// Só os campos que vieram, com o nome que o servidor lê.
const corpoDaCorretora = (campos = {}) =>
  Object.entries(CAMPOS_DA_CORRETORA).reduce(
    (corpo, [chave, nomeNoServidor]) =>
      campos[chave] === undefined
        ? corpo
        : { ...corpo, [nomeNoServidor]: campos[chave] },
    {}
  );

class ContratadosAPI extends ApiClient {
  constructor() {
    super('autonomia', { accountScoped: true });
  }

  lista() {
    return axios.get(`${this.url}/contratados`);
  }

  contratar(
    modelo,
    { nomeAgente, nomeCorretora, sobreCorretora, horarioEquipe, comportamento }
  ) {
    return axios.post(
      `${this.url}/contratados/${encodeURIComponent(modelo)}`,
      corpoDaCorretora({
        nomeAgente,
        nomeCorretora,
        sobreCorretora,
        horarioEquipe,
        comportamento,
      })
    );
  }

  salvarDados(agentId, campos) {
    return axios.patch(
      `${this.url}/agents/${agentId}/contratado`,
      corpoDaCorretora(campos)
    );
  }

  acesso(agentId) {
    return axios.get(`${this.url}/agents/${agentId}/acesso_da_seguradora`);
  }

  conferirAcesso(agentId, campos) {
    return axios.post(
      `${this.url}/agents/${agentId}/acesso_da_seguradora`,
      campos
    );
  }

  plano(agentId) {
    return axios.get(`${this.url}/agents/${agentId}/plano`);
  }

  aceitar(agentId, versao) {
    return axios.post(`${this.url}/agents/${agentId}/plano/aceitar`, {
      versao,
    });
  }

  parar(agentId, versao) {
    return axios.post(`${this.url}/agents/${agentId}/plano/parar`, { versao });
  }

  salvarComissao(agentId, percentual) {
    return axios.patch(`${this.url}/agents/${agentId}/acesso_da_seguradora`, {
      comissao_percentual: percentual,
    });
  }
}

export default new ContratadosAPI();
