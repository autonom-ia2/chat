import { computed, readonly, ref, shallowRef } from 'vue';

// A resposta que a pessoa está seguindo no celular (#4084). O Guia leva até a tela
// e sai da frente; os passos continuam a um toque, no pé da tela, enquanto ela
// estiver numa tela que faz parte da resposta.
const DAS_CONVERSAS = [
  'dashboard',
  'conversations',
  'inbox',
  'label',
  'team',
  'custom_view',
  'mentions',
  'unattended',
  'participating',
];
// Nestas partes do painel, a tela é o segundo pedaço do endereço.
const COM_TELAS_DENTRO = ['settings', 'autonomia'];

// A tela do menu a que o endereço pertence: abrir um detalhe, uma aba ou um
// formulário dela não muda de tela. `/app/accounts/1/settings/labels` -> settings/labels
export const telaDoEndereco = endereco => {
  const [tela, dentro] = endereco.split('/').filter(Boolean).slice(3);
  if (DAS_CONVERSAS.includes(tela)) return 'conversas';
  return COM_TELAS_DENTRO.includes(tela) ? `${tela}/${dentro}` : tela;
};

const passos = shallowRef(null);
const abertos = ref(false);
// #4083 — o que esta resposta pede para conferir, um a um. O card só conta como visto quando abre: com algo digitado em
// outro, a pessoa pode desistir da troca, e o botão dele continua. `indo`: o que ela tocou e ainda vai abrir.
const vistos = ref([]);
const indo = ref(null);
const proximo = computed(() =>
  passos.value?.aConferir.find(
    ({ chave }) => chave !== indo.value && !vistos.value.includes(chave)
  )
);
let telas = [];
let chegando = false;

export const usePassosDoGuia = () => {
  const indoVer = chave => {
    indo.value = chave;
    abertos.value = false;
    chegando = true;
  };
  const viu = servem => {
    const chaves = (passos.value?.aConferir || [])
      .filter(servem)
      .map(({ chave }) => chave);
    if (chaves.length) vistos.value = [...vistos.value, ...chaves];
  };
  // `agora`: o card acabou de abrir. O que já estava aberto só conta se foi nele que a pessoa tocou.
  const abriuCard = (id, agora) =>
    viu(
      ({ chave, card }) =>
        card === String(id) && (agora || chave === indo.value)
    );
  const naoAbriu = () => {
    indo.value = null;
  };

  // `mensagem`: a fala do Guia; o mesmo texto pode vir em outra. `enderecos`: as telas para onde esta resposta leva.
  // `aConferir`: os botões que o servidor escreveu, com o destino (`{ chave, rotulo, alvo, card }`). `vendo`: a chave da
  // tela que a pessoa tocou.
  const guardar = ({
    mensagem,
    texto,
    graficos,
    destaque,
    enderecos,
    aConferir = [],
    vendo,
  }) => {
    if (passos.value?.mensagem !== mensagem || passos.value?.texto !== texto)
      vistos.value = [];
    passos.value = { mensagem, texto, graficos, destaque, aConferir };
    telas = enderecos.map(telaDoEndereco);
    indoVer(vendo);
  };

  const tirar = () => {
    passos.value = null;
    abertos.value = false;
  };

  const mudouDeTela = endereco => {
    if (!passos.value) return;
    const tela = telaDoEndereco(endereco);
    if (!chegando && !telas.includes(tela)) tirar();
  };

  // O endereço pode levar a outro: vale também a tela em que ele parou. Conta até
  // quando a pessoa já estava lá.
  const chegou = endereco => {
    telas.push(telaDoEndereco(endereco));
    chegando = false;
    viu(({ chave, card }) => chave === indo.value && !card);
  };

  return {
    passos: readonly(passos),
    abertos,
    proximo,
    indo: readonly(indo),
    guardar,
    indoVer,
    abriuCard,
    naoAbriu,
    tirar,
    mudouDeTela,
    chegou,
  };
};
