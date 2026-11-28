// #3211 — os agentes prontos que a corretora contrata (Api::V1::Accounts::Autonomia::ContratadosController). A chave
// é a do catálogo do servidor (Autonomia::Agents::Contratados::MODELOS); a tela só mostra os modelos que conhece,
// porque os textos de cada um moram no i18n.
// #3273 — cada modelo tem um descritor: o ícone, o prefixo dos textos dele no i18n, o jeito de cadastrar o acesso ao
// fornecedor e para onde a tela navega para ver o modelo. Os textos que mudam de um modelo para outro moram sob o
// prefixo, com a mesma forma (`CARTAO.*`, `MODELO.*`, `ACESSO.*` e a parte do portal em `PAGINA.*`); os genéricos
// (`CONTRATAR.*`, `PLANO.*`, `ERRO.*`) ficam em AGENTS.CONTRATADOS. O prefixo da Universal é o de sempre: nenhuma chave
// dela mudou de lugar.
export const MODELO_UNIVERSAL = 'seguro_viagem_universal';

// Login e senha do portal do fornecedor (AcessoDaSeguradoraForm). O formulário de cada jeito fica no mapa da gaveta
// (components/pagina/formulariosDoAcesso.js).
export const ACESSO_USUARIO_E_SENHA = 'usuario_e_senha';

export const DESCRITORES = {
  [MODELO_UNIVERSAL]: {
    icone: 'i-lucide-plane',
    prefixo: 'AGENTS.CONTRATADOS',
    acesso: ACESSO_USUARIO_E_SENHA,
    destino: modelo => ({
      name: 'autonomia_contratado_modelo',
      params: { modelo },
    }),
  },
};

export const MODELOS_CONTRATADOS = Object.keys(DESCRITORES);

export const descritorDe = modelo => DESCRITORES[modelo] || null;

// Os mesmos limites do servidor (Contratados::Instrucao::MAX_NOME e MAX_SOBRE).
export const MAX_NOME = 120;
export const MAX_SOBRE = 1000;
