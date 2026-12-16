// #3211 — os agentes prontos que a corretora contrata (Api::V1::Accounts::Autonomia::ContratadosController). A chave
// é a do catálogo do servidor (Autonomia::Agents::Contratados::MODELOS); a tela só mostra os modelos que conhece,
// porque os textos de cada um moram no i18n.
// #3273 — cada modelo tem um descritor: o ícone, o prefixo dos textos dele no i18n, o jeito de cadastrar o acesso ao
// fornecedor e para onde a tela navega para ver o modelo. Os textos que mudam de um modelo para outro moram sob o
// prefixo, com a mesma forma (`CARTAO.*`, `MODELO.*`, `ACESSO.*` e a parte do portal em `PAGINA.*`); os genéricos
// (`CONTRATAR.*`, `PLANO.*`, `ERRO.*`) ficam em AGENTS.CONTRATADOS. O prefixo da Universal é o de sempre: nenhuma chave
// dela mudou de lugar.
export const MODELO_UNIVERSAL = 'seguro_viagem_universal';
export const MODELO_JUSTOS = 'seguro_auto_justos';
export const MODELO_GARANTIA = 'seguro_garantia_akad';

// Login e senha do portal do fornecedor (AcessoDaSeguradoraForm). O formulário de cada jeito fica no mapa da gaveta
// (components/pagina/formulariosDoAcesso.js).
export const ACESSO_USUARIO_E_SENHA = 'usuario_e_senha';
// O ID da corretora no fornecedor e o CNPJ dela, com a comissão escolhida (AcessoDaCorretoraJustosForm).
export const ACESSO_BROKER_E_CNPJ = 'broker_e_cnpj';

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
  // A rota do Justos é própria (sem `:modelo`), guardada pela flag dele (R-P30).
  [MODELO_JUSTOS]: {
    icone: 'i-lucide-car',
    prefixo: 'AGENTS.CONTRATADOS.JUSTOS',
    acesso: ACESSO_BROKER_E_CNPJ,
    destino: () => ({ name: 'autonomia_contratado_justos' }),
  },
  // #3967 — o Seguro Garantia Akad: login e senha, como a Universal, com os textos dele e a rota da própria flag.
  [MODELO_GARANTIA]: {
    icone: 'i-lucide-shield-check',
    prefixo: 'AGENTS.CONTRATADOS.GARANTIA',
    acesso: ACESSO_USUARIO_E_SENHA,
    destino: () => ({ name: 'autonomia_contratado_garantia' }),
  },
};

export const MODELOS_CONTRATADOS = Object.keys(DESCRITORES);

export const descritorDe = modelo => DESCRITORES[modelo] || null;

// A comissão da corretora na Justos, em pontos percentuais inteiros: a mesma faixa e o mesmo padrão do servidor
// (Seguradoras::Fornecedores::CATALOGO['justos'][:comissao]).
export const COMISSAO_DA_JUSTOS = { minima: 10, maxima: 25, padrao: 10 };

// Os mesmos limites do servidor (Contratados::Instrucao::MAX_NOME e MAX_SOBRE).
export const MAX_NOME = 120;
export const MAX_SOBRE = 1000;

// #3505 — o jeito de atender, os mesmos dois do servidor (Contratar::COMPORTAMENTOS, o par da Lia) e o mesmo padrão.
export const COMPORTAMENTOS = ['consultivo', 'objetivo'];
export const COMPORTAMENTO_PADRAO = 'consultivo';
