/* global axios */
import ApiClient from './ApiClient';

// #2897 — a carteira de seguros de Relacionamentos (relacionamentos/seguros…):
// a aba Seguros, a gaveta de um seguro com as escritas dela, o PDF e os seguros
// da ficha da pessoa e da empresa. Só existe em conta de seguros (o
// payload da conta diz `carteira_seguros`): fora dela toda rota responde 404.
//
// Os params e o corpo vão como o servidor espera; quem traduz o que a tela pede
// (datas, filtros) e dá nome às recusas é fonte/carteiraFonteReal.js. Pedido de
// lista que o servidor não conhece e escrita recusada respondem 422 com
// `{ error: "<código>" }`; 401 e 403 são de quem não pode ver ou editar a pessoa.
class RelacionamentosSegurosAPI extends ApiClient {
  constructor() {
    super('relacionamentos', { accountScoped: true });
  }

  lista(params) {
    return axios.get(`${this.url}/seguros`, { params });
  }

  contagens(params) {
    return axios.get(`${this.url}/seguros/contagens`, { params });
  }

  resumo() {
    return axios.get(`${this.url}/seguros/resumo`);
  }

  opcoesDeFiltro() {
    return axios.get(`${this.url}/seguros/opcoes_de_filtro`);
  }

  seguro(id) {
    return axios.get(`${this.url}/seguros/${id}`);
  }

  historia(id) {
    return axios.get(`${this.url}/seguros/${id}/historia`);
  }

  daPessoa(id) {
    return axios.get(`${this.url}/pessoas/${id}/seguros`);
  }

  // Só no Enterprise, com Empresas ligada na conta.
  daEmpresa(id) {
    return axios.get(`${this.url}/empresas/${id}/seguros`);
  }

  // `dados`: só os campos que mudaram.
  corrigir(id, dados) {
    return axios.patch(`${this.url}/seguros/${id}`, dados);
  }

  cancelar(id) {
    return axios.post(`${this.url}/seguros/${id}/cancelar`);
  }

  voltarAAtivo(id) {
    return axios.post(`${this.url}/seguros/${id}/voltar_a_ativo`);
  }

  // Devolve `{ url }`: um link que vale um minuto. Pedir na hora de abrir.
  linkDoPdf(id) {
    return axios.get(`${this.url}/seguros/${id}/pdf`);
  }

  // `eApolice`: a leitura disse que não é uma apólice, e a pessoa disse que é.
  guardarPdf(id, arquivo, { eApolice = false } = {}) {
    const corpo = new FormData();
    corpo.append('arquivo', arquivo);
    if (eApolice) corpo.append('eApolice', true);
    return axios.post(`${this.url}/seguros/${id}/pdf`, corpo, {
      headers: { 'Content-Type': 'multipart/form-data' },
    });
  }

  tirarPdf(id) {
    return axios.delete(`${this.url}/seguros/${id}/pdf`);
  }

  // #4148 — o "Desfazer" de quem acabou de guardar o primeiro PDF. `guardado`: o
  // `pdfGuardado` que o guardar devolveu.
  desfazerPdf(id, guardado) {
    return axios.delete(`${this.url}/seguros/${id}/pdf`, {
      data: { desfazer: guardado },
    });
  }

  // #2899 (E6.2) — anexar o PDF e ver o que mudou: enviar o arquivo para ler
  // (responde o id da leitura), perguntar pela leitura até sair de "lendo" e
  // guardar com os campos escolhidos (`usar`: nomes dos campos da gaveta).
  lerPdf(id, arquivo) {
    const corpo = new FormData();
    corpo.append('arquivo', arquivo);
    return axios.post(`${this.url}/seguros/${id}/pdf/leitura`, corpo, {
      headers: { 'Content-Type': 'multipart/form-data' },
    });
  }

  leituraDoPdf(id, leituraId) {
    return axios.get(`${this.url}/seguros/${id}/pdf/leitura/${leituraId}`);
  }

  guardarPdfLido(id, leituraId, usar) {
    return axios.post(`${this.url}/seguros/${id}/pdf`, { leituraId, usar });
  }

  // #4066 — o PDF guardado está diferente do cadastro: resolver com um toque
  // (`usar`: 'pdf', 'cadastro', 'certo', 'e_apolice' ou 'apolice_nova', que
  // devolve o seguro novo) e desfazer. `versao` é a do aviso que a pessoa viu.
  conferirPdf(id, { usar, versao }) {
    return axios.post(`${this.url}/seguros/${id}/pdf/conferencia`, {
      usar,
      versao,
    });
  }

  desfazerConferencia(id, versao) {
    return axios.delete(`${this.url}/seguros/${id}/pdf/conferencia`, {
      data: { versao },
    });
  }

  // #2899 (E6.5) — o seguro que a pessoa tem em outra corretora: os PDFs que
  // já chegaram nas conversas dela, ler um PDF (o arquivo, ou `anexoId` de um
  // PDF da conversa), perguntar pela leitura e guardar com o que foi conferido.
  arquivosDeFora(pessoaId) {
    return axios.get(
      `${this.url}/pessoas/${pessoaId}/seguros_de_fora/arquivos`
    );
  }

  lerDeFora(pessoaId, { arquivo = null, anexoId = null }) {
    const url = `${this.url}/pessoas/${pessoaId}/seguros_de_fora/leitura`;
    if (anexoId) return axios.post(url, { anexoId });
    const corpo = new FormData();
    corpo.append('arquivo', arquivo);
    return axios.post(url, corpo, {
      headers: { 'Content-Type': 'multipart/form-data' },
    });
  }

  leituraDeFora(pessoaId, leituraId) {
    return axios.get(
      `${this.url}/pessoas/${pessoaId}/seguros_de_fora/leitura/${leituraId}`
    );
  }

  // `dados`: { leituraId, querLembrete, campos: { tipo, seguradora, termina,
  // corretora }, confirmados }.
  guardarDeFora(pessoaId, dados) {
    return axios.post(`${this.url}/pessoas/${pessoaId}/seguros_de_fora`, dados);
  }

  // Só o seguro de outra corretora se apaga.
  apagar(id) {
    return axios.delete(`${this.url}/seguros/${id}`);
  }

  // #2899 (E6.6) — seu seguro em palavras simples.
  palavras(id) {
    return axios.get(`${this.url}/seguros/${id}/palavras`);
  }

  escreverPalavras(id) {
    return axios.post(`${this.url}/seguros/${id}/palavras/escrever`);
  }

  salvarPalavras(id, texto) {
    return axios.put(`${this.url}/seguros/${id}/palavras`, { texto });
  }

  enviarPalavras(id) {
    return axios.post(`${this.url}/seguros/${id}/palavras/enviar`);
  }

  // #2898 — a renovação no funil. Os ajustes da conta (em que funil e etapa a
  // renovação aparece, quantos dias antes, o lembrete ao cliente) e o que
  // a tela precisa para mostrá-los.
  renovacoes() {
    return axios.get(`${this.url}/seguros/renovacoes`);
  }

  // `ajustes`: { funilId, etapaId, dias } e, com a cotação da renovação ligada,
  // { quemCota, quemEnvia, quemResponde, caixaId }. O lembrete ao cliente vai
  // sozinho: { avisarCliente, avisoCaixaId } (#4143).
  salvarRenovacoes(ajustes) {
    return axios.put(`${this.url}/seguros/renovacoes`, ajustes);
  }

  resultados() {
    return axios.get(`${this.url}/seguros/resultados`);
  }

  // #2901 (E8) — a cotação da renovação: o consumo de cotações do mês (só
  // contagens) e "Enviar proposta" no seguro (devolve o seguro, já com a
  // cotação de agora).
  cotacoes() {
    return axios.get(`${this.url}/seguros/cotacoes`);
  }

  enviarProposta(id) {
    return axios.post(`${this.url}/seguros/${id}/enviar_proposta`);
  }

  renovou(id) {
    return axios.post(`${this.url}/seguros/${id}/renovou`);
  }

  // `dados`: { motivo, texto } (o texto só vai no motivo "outro").
  naoRenovou(id, dados) {
    return axios.post(`${this.url}/seguros/${id}/nao_renovou`, dados);
  }

  desfazerDesfecho(id) {
    return axios.post(`${this.url}/seguros/${id}/desfazer_desfecho`);
  }

  // A apólice nova de um seguro que renovou, escrita à mão. `dados`:
  // { anteriorId, tipo, seguradora, numero, comeca, termina, valor, bem }.
  criar(dados) {
    return axios.post(`${this.url}/seguros`, dados);
  }

  // O selo de seguro das pessoas de uma página da lista de pessoas: de quem tem
  // seguro, `{ <id da pessoa>: { quantos, selo, tipo, dias } }`. `ids` são só
  // os da página (vão como `pessoa_ids[]`); o servidor recusa mais de 100.
  resumoPorPessoa(ids) {
    return axios.get(`${this.url}/seguros/resumo_por_dono`, {
      params: { pessoa_ids: ids },
    });
  }
}

export default new RelacionamentosSegurosAPI();
