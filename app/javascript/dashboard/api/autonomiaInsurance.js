/* global axios */
import ApiClient from './ApiClient';

// Módulo Cotação (Insurance). Uma conexão por provider e conta; a senha só viaja no POST de
// criação e nunca volta em nenhuma resposta (o backend devolve apenas `username_hint`).
const CAMPOS_DA_LIA = {
  nomeAgente: 'name',
  nomeCorretora: 'broker_name',
  sobreCorretora: 'about_broker',
  comportamento: 'behavior',
  horarioEquipe: 'team_hours',
  // #3504 PR 4: { auto: [ids ligados] }, só na alteração.
  perguntas: 'questions',
};

const corpoDaLia = (campos = {}) =>
  Object.entries(CAMPOS_DA_LIA).reduce(
    (corpo, [chave, nomeNoServidor]) =>
      campos[chave] === undefined
        ? corpo
        : { ...corpo, [nomeNoServidor]: campos[chave] },
    {}
  );

class AutonomiaInsuranceAPI extends ApiClient {
  constructor() {
    super('autonomia/insurance', { accountScoped: true });
  }

  getConnection(provider = 'agger') {
    return axios.get(`${this.url}/connection`, { params: { provider } });
  }

  connect({ username, password }, provider = 'agger') {
    return axios.post(`${this.url}/connection`, {
      provider,
      connection: { username, password },
    });
  }

  reconnect(provider = 'agger') {
    return axios.post(`${this.url}/connection/reconnect`, { provider });
  }

  rescan(provider = 'agger') {
    return axios.post(`${this.url}/connection/scan`, { provider });
  }

  removeConnection(provider = 'agger') {
    return axios.delete(`${this.url}/connection`, { params: { provider } });
  }

  // #3719 PR 3c — a cobrança do Agente de Cotação: o plano para a faixa (`payload` nulo = sem plano), aceitar e parar
  // com a `versao` da janela lida, e a oferta (o preço) com o "Quero testar grátis". Só quem administra grava.
  plano() {
    return axios.get(`${this.url}/plano`);
  }

  aceitarPlano(versao) {
    return axios.post(`${this.url}/plano/aceitar`, { versao });
  }

  pararPlano(versao) {
    return axios.post(`${this.url}/plano/parar`, { versao });
  }

  oferta() {
    return axios.get(`${this.url}/oferta`);
  }

  comecarOferta() {
    return axios.post(`${this.url}/oferta/comecar`);
  }

  // O Agente de Cotação da conta. `payload` nulo = ainda não existe.
  getQuoteAgent() {
    return axios.get(`${this.url}/quote_agent`);
  }

  // #3518 — criar e alterar a Lia com os campos do formulário da corretora (DadosDaCorretoraForm): o nome do agente,
  // o nome e a apresentação da corretora, o jeito de atender e os 7 dias da equipe (formato do `working_hours`). Só vão
  // os campos que vieram; na alteração, o que não vai fica como está guardado.
  //   createQuoteAgent -> 201 { payload } | 409 { payload } (já existia) | 422 { error, code, campo }
  //   updateQuoteAgent -> 200 { payload } | 404 | 422 { error, code, campo }
  createQuoteAgent(campos) {
    return axios.post(`${this.url}/quote_agent`, {
      quote_agent: corpoDaLia(campos),
    });
  }

  // #3704 — a medida da conta (os últimos 30 dias, sem janela): `quotes` é quantas cotações a conta fez.
  getMeasurement() {
    return axios.get(`${this.url}/measurement`);
  }

  updateQuoteAgent(campos) {
    return axios.patch(`${this.url}/quote_agent`, {
      quote_agent: corpoDaLia(campos),
    });
  }
}

export default new AutonomiaInsuranceAPI();
