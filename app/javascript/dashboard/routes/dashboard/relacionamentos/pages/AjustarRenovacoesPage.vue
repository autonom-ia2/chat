<script setup>
import { computed, nextTick, onMounted, ref, useId, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { onBeforeRouteLeave, useRoute, useRouter } from 'vue-router';
import { useEventListener } from '@vueuse/core';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  FALTAS,
  faltaNosAjustes,
  ondeFicam,
  quantosEntram,
} from '../carteira/ajustesDaRenovacao';
import { chaveDaRecusa } from '../carteira/recusas';
import { useAjustesDaRenovacao } from '../carteira/useAjustesDaRenovacao';
import { useContaDeSeguros } from '../carteira/useContaDeSeguros';
import {
  FUNIL_INCOMPLETO,
  useCriarFunilDeRenovacoes,
} from '../carteira/useCriarFunilDeRenovacoes';
import { usePodeAjustarRenovacoes } from '../carteira/usePodeAjustarRenovacoes';
import { SITUACAO, situacaoDoAviso } from '../carteira/avisoAoCliente';
import { ESTADOS_DA_FICHA as ESTADOS } from '../ficha/useEstadoDaFicha';
import { ABA_SEGUROS } from '../fonte/gruposDeSeguros';
import { pecaPedida } from '../fonte/modoCarteira';
import { usarDemo } from '../fonte/modoDemo';
import { renovacoesFonte } from '../fonte/renovacoesFonte';
import ErroComTentarDeNovo from '../components/comum/ErroComTentarDeNovo.vue';
import VazioComUmBotao from '../components/comum/VazioComUmBotao.vue';
import AvisoVivo from '../components/ficha/AvisoVivo.vue';
import VoltarDoTrazer from '../components/carteira/trazer/VoltarDoTrazer.vue';
import AvisoAoCliente from '../components/carteira/renovacao/AvisoAoCliente.vue';
import CampoDeDias from '../components/carteira/renovacao/CampoDeDias.vue';
import CartaoDeAjuste from '../components/carteira/renovacao/CartaoDeAjuste.vue';
import CotacaoDaRenovacao from '../components/carteira/renovacao/CotacaoDaRenovacao.vue';
import DialogoDeConfirmacao from '../components/carteira/DialogoDeConfirmacao.vue';
import OndeFicamAsRenovacoes from '../components/carteira/renovacao/OndeFicamAsRenovacoes.vue';

// #2898 — "Ajustar renovações": em que funil a renovação de cada seguro
// aparece e quantos dias antes do fim. Um cartão por pergunta e um Salvar,
// sempre ligado (sem mudança, ou faltando algo, o clique diz o que é e leva o
// foco até lá). Os dias já vêm respondidos, e a pergunta deles só aparece com o
// funil escolhido; enquanto ninguém escolhe, nenhuma renovação aparece.
// #4143 — em cima, "Lembrar o cliente no WhatsApp" (AvisoAoCliente.vue): o toque
// liga e já guarda, sem passar pelo Salvar e sem precisar de funil. As
// perguntas da equipe ficam resumidas numa frase, com "Mudar"; elas já vêm
// abertas quando falta escolher o funil, quando ele parou de servir e com a
// cotação da renovação ligada. A barra do Salvar só aparece quando a pessoa
// mexe nelas; salvou ou cancelou, a tela volta ao resumo.
// Quem não pode mudar (carteira/usePodeAjustarRenovacoes.js) lê como está o
// lembrete e a escolha de hoje, e não vê Salvar. Quem o servidor não deixa nem ler (401 ou
// 403) lê que não tem acesso e ganha o "Voltar": "tente de novo" nunca
// resolveria. Conta sem a carteira de seguros não chama rota nenhuma e volta
// para a lista.
// O funil escolhido que foi arquivado ou apagado (carteira/funilDasRenovacoes.js)
// para as renovações: o aviso no topo do cartão do funil diz isso e pede outro
// funil; o Salvar pede o funil enquanto a pessoa não escolhe.
// #2901 (E8) — com a cotação da renovação ligada na conta (`cotacaoLiberada`),
// soma-se o cartão "Cotação da renovação" (CotacaoDaRenovacao.vue), que entra
// no mesmo Salvar. Sem a chave, a tela é a da E5.
// #3057 — a conta sem funil não manda mais a pessoa ao CRM para voltar depois:
// quem pode criar funil no CRM ganha "Criar o funil de renovações para mim"
// (carteira/useCriarFunilDeRenovacoes.js, o mesmo caminho do CRM com o modelo
// Renovação). Criado, o funil e a primeira etapa já ficam escolhidos, e o
// recado no cartão pede só o Salvar. A tela não salva sozinha: a regra dela é
// uma ação só, Salvar, e a pessoa ainda vê os dias antes de guardar. Na demonstração a conta sempre tem funis, e o botão não existe.
// Se o funil nasceu mas uma etapa falhou (carteira/useCriarFunilDeRenovacoes.js,
// FUNIL_INCOMPLETO), "tente de novo" criaria outro funil: o recado manda
// conferir o funil no CRM, e o que nasceu fica escolhido. "Tente de novo" é só
// para a falha antes de o funil existir.
// Sair da tela com algo não salvo pergunta antes ("Sair sem salvar?"), com
// "Salvar ajustes" e "Sair sem salvar". A tela nunca salva sozinha: salvar,
// aqui, é o toque da pessoa. Esc só fecha a pergunta.
const { t } = useI18n();
const ta = (chave, valores, plural) =>
  t(`RELACIONAMENTOS_CARTEIRA.AJUSTES.${chave}`, valores, plural);
const route = useRoute();
const router = useRouter();
const id = useId();

const demo = usarDemo(route.query);
const temCarteira = useContaDeSeguros(demo);
const podeAjustar = usePodeAjustarRenovacoes();
const fonte = renovacoesFonte({ demo, peca: pecaPedida(route.query) });
const tela = useAjustesDaRenovacao(fonte);
const { conta, rascunho } = tela;
const funilNovo = useCriarFunilDeRenovacoes();

const raiz = useTemplateRef('raiz');
const onde = useTemplateRef('onde');
const cotacao = useTemplateRef('cotacao');
// O que o Salvar tem a dizer: { tipo: 'alerta' | 'feito', texto }.
const recado = ref({ tipo: '', texto: '' });
const falta = ref('');
// O que o "Criar o funil" tem a dizer, no cartão do funil.
const recadoDoFunil = ref({ tipo: '', texto: '' });
const dialogoDeSair = useTemplateRef('dialogoDeSair');
// Para onde a pessoa ia quando a tela perguntou "Sair sem salvar?".
const saidaPendente = ref(null);
let saiSemSalvar = false;

const pronto = computed(() => tela.estado.value === ESTADOS.PRONTO);
// Na demonstração tudo aparece, como na lista e na ficha.
const podeMudar = computed(
  () => (fonte.usaDemo || podeAjustar.value) && !conta.value?.semPermissao
);
const temFunis = computed(() => Boolean(conta.value?.funis?.length));
const funilCriado = computed(() =>
  recadoDoFunil.value.tipo === 'feito' ? recadoDoFunil.value.texto : ''
);
const podeCriarFunil = computed(
  () => !fonte.usaDemo && funilNovo.podeCriar.value
);
// A conta já escolheu, e o funil escolhido ainda serve.
const temFunilQueServe = computed(
  () => tela.jaEscolheu.value && !tela.funilParou.value
);
// O da cotação, quando a chave dela está ligada na conta.
const comCotacao = computed(() => Boolean(conta.value?.cotacaoLiberada));

// #4143 — as perguntas da equipe: abertas quando falta escolher o funil, quando
// a pessoa tocou em "Mudar" ou com a cotação, que tem o próprio cartão.
const mudando = ref(false);
const equipeAberta = computed(
  () => mudando.value || !temFunilQueServe.value || comCotacao.value
);
// Na primeira escolha, a etapa e os dias já vêm prontos: a pessoa escolhe só o
// funil e lê onde e quando as renovações vão aparecer. Mudar isso é o "Mudar".
const primeiraEscolha = computed(
  () => !temFunilQueServe.value && !comCotacao.value
);
const vaoAparecer = computed(() => {
  const escolha = ondeFicam(conta.value.funis, rascunho.value);
  const { dias } = rascunho.value;
  return primeiraEscolha.value && escolha
    ? t(
        'AVISO_DE_RENOVACAO.EQUIPE.VAO_APARECER',
        { ...escolha, count: dias },
        dias
      )
    : '';
});
const apoioDaEquipe = computed(() =>
  temFunis.value && !tela.funilParou.value
    ? t('AVISO_DE_RENOVACAO.EQUIPE.ESCOLHA')
    : ''
);
const rotuloDeSalvar = computed(() => {
  if (comCotacao.value) return ta('SALVAR');
  return primeiraEscolha.value
    ? t('AVISO_DE_RENOVACAO.EQUIPE.SALVAR_FUNIL')
    : t('AVISO_DE_RENOVACAO.EQUIPE.SALVAR');
});
const botaoMudar = useTemplateRef('botaoMudar');
const resumoDaEquipe = computed(() => {
  const escolha = ondeFicam(conta.value.funis, tela.salvos.value);
  const dias = tela.salvos.value?.dias;
  return escolha
    ? t('AVISO_DE_RENOVACAO.EQUIPE.RESUMO', { ...escolha, count: dias }, dias)
    : '';
});

const ERRO_DO_AVISO = {
  ligar: () => t('AVISO_DE_RENOVACAO.NAO_LIGOU'),
  autorizar: () => t('AVISO_DE_RENOVACAO.NAO_AUTORIZOU'),
  desligar: () => t('AVISO_DE_RENOVACAO.NAO_DESLIGOU'),
  mudar: () => t('AVISO_DE_RENOVACAO.NAO_MUDOU'),
  pedir: () => t('AVISO_DE_RENOVACAO.NAO_PEDIU'),
};
const erroDoAviso = computed(
  () => ERRO_DO_AVISO[tela.erroDoAviso.value]?.() ?? ''
);
const conectarWhatsapp = () => router.push({ name: 'settings_inbox_new' });
// A aba Conexão do WhatsApp que caiu já mostra o QR.
const reconectarWhatsapp = inboxId =>
  router.push({
    name: 'settings_inbox_show',
    params: { inboxId, tab: 'connection' },
  });

// Para quem só lê: ligado e saindo, ligado e parado, ou desligado.
const SAINDO = [SITUACAO.LIGADO, SITUACAO.EM_ANALISE];
const DESLIGADO = [SITUACAO.DESLIGADO, SITUACAO.SEM_WHATSAPP];
const lembreteDeHoje = computed(() => {
  const situacao = situacaoDoAviso(conta.value.aviso);
  if (DESLIGADO.includes(situacao)) {
    return t('AVISO_DE_RENOVACAO.SO_VER.DESLIGADO');
  }
  return SAINDO.includes(situacao)
    ? t('AVISO_DE_RENOVACAO.SO_VER.LIGADO')
    : t('AVISO_DE_RENOVACAO.SO_VER.PARADO');
});

// "Com 60 dias, 12 seguros já entram em renovação."
const efeito = computed(() => {
  const { dias } = rascunho.value;
  if (!dias) return '';
  const entram = quantosEntram(conta.value.vencimentos, dias);
  return [
    ta('DIAS.COM_DIAS', { count: dias }, dias),
    ta('DIAS.ENTRAM', { count: entram }, entram),
  ].join(' ');
});

// A escolha de hoje, para quem só lê. O funil que parou vem antes: a pessoa
// precisa saber que as renovações não estão aparecendo.
const escolhaDeHoje = computed(() => {
  if (tela.funilParou.value) return ta(`HOJE_PAROU.${tela.funilParou.value}`);
  const escolha = ondeFicam(conta.value.funis, rascunho.value);
  const { dias } = rascunho.value;
  return escolha
    ? ta('HOJE', { ...escolha, count: dias }, dias)
    : ta('HOJE_SEM_FUNIL');
});

const SEM_RECADO = Object.freeze({ tipo: '', texto: '' });
// Mexer em qualquer escolha, ou salvar, tira também o recado do funil criado.
const semRecado = () => {
  recado.value = SEM_RECADO;
  recadoDoFunil.value = SEM_RECADO;
  falta.value = '';
};
const mudar = novo => {
  rascunho.value = novo;
  semRecado();
};
// A barra do Salvar: com algo mexido, com a pessoa em "Mudar" ou com um recado.
const comBarra = computed(
  () => mudando.value || tela.mudou.value || Boolean(recado.value.tipo)
);
const abrirEquipe = async () => {
  semRecado();
  mudando.value = true;
  await nextTick();
  onde.value?.focar(FALTAS.FUNIL);
};
// De volta ao resumo, com o foco no "Mudar".
const fecharEquipe = async () => {
  mudando.value = false;
  await nextTick();
  botaoMudar.value?.$el.focus();
};
const cancelar = () => {
  tela.cancelar();
  semRecado();
  fecharEquipe();
};
const alertar = texto => {
  recado.value = { tipo: 'alerta', texto };
};

const focarOQueFalta = async () => {
  await nextTick();
  if (falta.value === FALTAS.DIAS) {
    document.getElementById(`${id}-dias`)?.focus();
    return;
  }
  if (falta.value === FALTAS.CAIXA) {
    cotacao.value?.focar();
    return;
  }
  onde.value?.focar(falta.value);
};

// O funil ou a etapa que o servidor recusou já não existe (ou o WhatsApp, ou o
// Agente de Cotação, ou a própria cotação, que foi desligada): a tela relê o
// que a conta tem, e o aviso continua dizendo o que fazer.
const CONTA_MUDOU = [
  'funil_desconhecido',
  'etapa_de_outro_funil',
  'caixa_invalida',
  'caixa_distribui',
  'sem_agente_de_cotacao',
  'cotacao_desligada',
];

// Um pedido por vez: o segundo clique, com o primeiro ainda a caminho, não
// manda outro pedido nem troca o "Ajustes salvos." por um alerta.
// Devolve se guardou.
const salvar = async () => {
  if (tela.salvando.value) return false;
  falta.value = faltaNosAjustes(rascunho.value, conta.value.funis);
  if (falta.value) {
    alertar(ta(`FALTA.${falta.value}`));
    focarOQueFalta();
    return false;
  }
  if (!tela.mudou.value) {
    alertar(ta('NADA_MUDOU'));
    return false;
  }
  if (await tela.salvar()) {
    recadoDoFunil.value = SEM_RECADO;
    recado.value = {
      tipo: 'feito',
      texto: t('AVISO_DE_RENOVACAO.EQUIPE.SALVO'),
    };
    fecharEquipe();
    return true;
  }
  const codigo = tela.recusa.value;
  alertar(
    t(chaveDaRecusa(codigo, 'RELACIONAMENTOS_CARTEIRA.AJUSTES.ERRO_SALVAR'))
  );
  if (CONTA_MUDOU.includes(codigo)) tela.carregar();
  return false;
};

// Criou: o funil e a primeira etapa ficam escolhidos, e o foco vai ao funil
// (o leitor de tela ouve qual é). O recado diz se é para conferir as etapas
// no CRM (`incompleto`). Se a releitura dos funis falha depois de criar, o
// rascunho fica como a pessoa deixou (nada de recarregar a tela, que apagaria
// o que ela mexeu) e o recado manda escolher o funil novo na lista.
const recadoDoCriado = (funil, incompleto) => {
  if (incompleto) {
    return {
      tipo: 'alerta',
      texto: ta('ONDE.FUNIL_INCOMPLETO', { funil: funil.name }),
    };
  }
  return {
    tipo: 'feito',
    texto: ta('ONDE.FUNIL_CRIADO', { funil: funil.name }),
  };
};
// Relê só a conta; se nem isso deu, o recado já diz o que fazer.
const relerAConta = async () => {
  try {
    await tela.relerConta();
  } catch {
    // O recado na tela já explica; a lista de funis fica como estava.
  }
};
const escolherOFunilCriado = async (funil, incompleto = false) => {
  semRecado();
  try {
    await tela.escolherFunilNovo(funil.id);
  } catch {
    recadoDoFunil.value = {
      tipo: 'alerta',
      texto: ta('ONDE.FUNIL_SEM_ESCOLHA', { funil: funil.name }),
    };
    await relerAConta();
    return;
  }
  recadoDoFunil.value = recadoDoCriado(funil, incompleto);
  await nextTick();
  onde.value?.focar(FALTAS.FUNIL);
};
// Não criou: o recado diz para tentar de novo, e a tela relê só a conta (o
// rascunho fica como a pessoa deixou).
const criarFunil = async () => {
  if (funilNovo.criando.value) return;
  recadoDoFunil.value = SEM_RECADO;
  let funil;
  try {
    funil = await funilNovo.criar();
  } catch (falha) {
    if (falha?.name === FUNIL_INCOMPLETO) {
      await escolherOFunilCriado(falha.funil, true);
      return;
    }
    recadoDoFunil.value = {
      tipo: 'alerta',
      texto: ta('ONDE.ERRO_CRIAR_FUNIL'),
    };
    await relerAConta();
    return;
  }
  await escolherOFunilCriado(funil);
};

const voltar = () =>
  router.push({ name: 'relationships_home', query: { aba: ABA_SEGUROS } });
const abrirCrm = () => router.push({ name: 'crm_kanban_index' });

const temAlgoSemSalvar = () =>
  pronto.value && podeMudar.value && tela.mudou.value;
onBeforeRouteLeave(destino => {
  if (saiSemSalvar || !temAlgoSemSalvar()) return true;
  saidaPendente.value = destino;
  dialogoDeSair.value?.abrir();
  return false;
});
// A licença de sair sem perguntar vale só para esta saída: se a navegação
// não acontecer, a próxima saída pergunta de novo.
const seguirSaida = async () => {
  const destino = saidaPendente.value;
  saidaPendente.value = null;
  dialogoDeSair.value?.fechar();
  try {
    if (destino) await router.push(destino);
  } finally {
    saiSemSalvar = false;
  }
};
const sairSemSalvar = () => {
  saiSemSalvar = true;
  seguirSaida();
};
// Salvou: segue para onde ia. Não salvou: a pergunta fecha e o rodapé diz o
// que falta ou o que houve, como no Salvar de sempre.
const salvarESair = async () => {
  if (await salvar()) {
    await seguirSaida();
    return;
  }
  saidaPendente.value = null;
  dialogoDeSair.value?.fechar();
};

// Fechar a aba ou recarregar com algo não salvo: o navegador pergunta antes.
useEventListener(window, 'beforeunload', evento => {
  if (!temAlgoSemSalvar()) return;
  evento.preventDefault();
  // Navegadores mais antigos só perguntam com o returnValue preenchido.
  // eslint-disable-next-line no-param-reassign
  evento.returnValue = '';
});

onMounted(async () => {
  if (!temCarteira.value) {
    router.replace({ name: 'relationships_home' });
    return;
  }
  tela.carregar();
  await nextTick();
  raiz.value?.querySelector('[data-titulo-da-tela]')?.focus();
});
</script>

<template>
  <section
    ref="raiz"
    data-carteira="ajustes"
    class="flex flex-col w-full h-full bg-n-surface-1"
  >
    <main v-if="temCarteira" class="flex flex-col flex-1 overflow-y-auto">
      <div
        class="flex flex-col flex-1 w-full max-w-3xl gap-4 px-4 pt-8 pb-12 mx-auto md:gap-6 md:px-8"
      >
        <VoltarDoTrazer :aba="ABA_SEGUROS" />
        <h1
          data-titulo-da-tela
          tabindex="-1"
          class="m-0 text-3xl font-bold tracking-tight outline-none md:text-4xl text-n-slate-12"
        >
          {{ ta('TITULO') }}
        </h1>
        <!-- A região viva mora fora do que abre e fecha: nasce vazia, que é como
             o leitor de tela anuncia o "Salvo." que chega. -->
        <AvisoVivo :texto="recado.tipo === 'feito' ? recado.texto : ''" />

        <!-- Os dois cartões que vêm. -->
        <div
          v-if="tela.estado.value === ESTADOS.CARREGANDO"
          data-carteira="carregando"
          role="status"
          aria-busy="true"
          class="flex flex-col gap-4 md:gap-6"
        >
          <span class="sr-only">
            {{ t('RELACIONAMENTOS.COMUM.CARREGANDO') }}
          </span>
          <span
            v-for="altura in ['h-48', 'h-24']"
            :key="altura"
            aria-hidden="true"
            class="rounded-2xl bg-n-slate-3 dark:bg-n-slate-5 animate-pulse motion-reduce:animate-none"
            :class="altura"
          />
        </div>
        <div
          v-else-if="tela.estado.value === ESTADOS.SEM_ACESSO"
          data-carteira="ajustes-sem-acesso"
        >
          <VazioComUmBotao
            :frase="ta('SEM_ACESSO')"
            :botao="ta('VOLTAR_ROTULO')"
            @acao="voltar"
          />
        </div>
        <div v-else-if="!pronto" data-carteira="erro">
          <ErroComTentarDeNovo :mensagem="ta('ERRO')" @tentar="tela.carregar" />
        </div>
        <div
          v-else-if="!podeMudar"
          data-carteira="ajustes-so-leitura"
          class="flex flex-col gap-4"
        >
          <p
            data-carteira="lembrete-de-hoje"
            class="m-0 text-lg text-n-slate-12"
          >
            {{ lembreteDeHoje }}
          </p>
          <p
            data-carteira="escolha-de-hoje"
            class="m-0 text-lg text-n-slate-12"
          >
            {{ escolhaDeHoje }}
          </p>
          <p
            data-carteira="sem-permissao"
            class="m-0 text-base text-n-slate-11"
          >
            {{ t('AVISO_DE_RENOVACAO.SO_VER.MUDAR') }}
          </p>
        </div>
        <template v-else>
          <!-- Em "Mudar", a tela é só das perguntas da equipe. -->
          <AvisoAoCliente
            v-if="!mudando"
            :aviso="conta.aviso"
            :mudando="tela.mudandoAviso.value"
            :erro="erroDoAviso"
            @mudar="tela.mudarAviso"
            @conectar="conectarWhatsapp"
            @reconectar="reconectarWhatsapp"
          />
          <section
            v-if="!equipeAberta"
            data-carteira="resumo-da-equipe"
            class="flex items-start justify-between gap-4 px-4 md:px-6"
          >
            <div class="flex flex-col min-w-0 gap-2">
              <h2 class="m-0 text-base font-semibold text-n-slate-12">
                {{ t('AVISO_DE_RENOVACAO.EQUIPE.TITULO') }}
              </h2>
              <p class="m-0 text-base text-n-slate-11">{{ resumoDaEquipe }}</p>
              <p
                v-if="recado.tipo === 'feito'"
                data-carteira="ajustes-salvos"
                class="m-0 text-base font-medium text-n-teal-11"
              >
                {{ recado.texto }}
              </p>
            </div>
            <Button
              ref="botaoMudar"
              slate
              faded
              size="lg"
              class="shrink-0"
              data-carteira="mudar-equipe"
              :label="t('AVISO_DE_RENOVACAO.EQUIPE.MUDAR')"
              @click="abrirEquipe"
            />
          </section>
          <CartaoDeAjuste
            v-if="equipeAberta"
            marca="ajuste-onde"
            :titulo="t('AVISO_DE_RENOVACAO.EQUIPE.TITULO')"
            :apoio="apoioDaEquipe"
          >
            <Banner
              v-if="tela.funilParou.value"
              color="amber"
              role="alert"
              data-carteira="funil-parou"
              :data-estado="tela.funilParou.value"
            >
              <span class="text-n-slate-12">
                {{ ta(`PAROU.${tela.funilParou.value}`) }}
              </span>
            </Banner>
            <OndeFicamAsRenovacoes
              ref="onde"
              :model-value="rascunho"
              :funis="conta.funis"
              :falta="falta"
              :id-do-aviso="`${id}-recado`"
              :pode-criar="podeCriarFunil"
              :criando="funilNovo.criando.value"
              :so-funil="primeiraEscolha"
              @update:model-value="mudar"
              @abrir-crm="abrirCrm"
              @criar-funil="criarFunil"
            />
            <p
              v-if="vaoAparecer"
              data-carteira="vao-aparecer"
              aria-live="polite"
              class="m-0 text-base text-n-slate-12"
            >
              {{ vaoAparecer }}
            </p>
            <!-- A região viva nasce vazia (é assim que o leitor de tela anuncia
                 o texto que chega) e não ocupa lugar; o recado à vista vem à
                 parte. -->
            <AvisoVivo :texto="funilCriado" />
            <p
              v-if="funilCriado"
              data-carteira="funil-criado"
              class="m-0 text-base font-medium text-n-teal-11"
            >
              {{ funilCriado }}
            </p>
            <p
              v-if="recadoDoFunil.tipo === 'alerta'"
              data-carteira="funil-nao-criado"
              role="alert"
              class="m-0 text-base font-medium text-n-ruby-11"
            >
              {{ recadoDoFunil.texto }}
            </p>
          </CartaoDeAjuste>

          <template v-if="temFunis && equipeAberta">
            <CartaoDeAjuste
              v-if="rascunho.funilId && !primeiraEscolha"
              marca="ajuste-dias"
              :titulo="ta('DIAS.TITULO')"
            >
              <div class="flex flex-col gap-2">
                <label :for="`${id}-dias`" class="sr-only">
                  {{ ta('DIAS.ROTULO') }}
                </label>
                <div data-carteira="dias-antes">
                  <CampoDeDias
                    :id="`${id}-dias`"
                    :model-value="rascunho.dias"
                    :invalido="falta === FALTAS.DIAS"
                    :descrito-por="
                      falta === FALTAS.DIAS ? `${id}-recado` : undefined
                    "
                    @update:model-value="mudar({ ...rascunho, dias: $event })"
                  />
                </div>
                <p
                  data-carteira="efeito-dias"
                  aria-live="polite"
                  class="m-0 text-sm text-n-slate-11"
                >
                  {{ efeito }}
                </p>
              </div>
            </CartaoDeAjuste>

            <CartaoDeAjuste
              v-if="comCotacao"
              marca="ajuste-cotacao"
              :titulo="ta('COTACAO.TITULO')"
            >
              <CotacaoDaRenovacao
                ref="cotacao"
                :model-value="rascunho"
                :conta="conta"
                :consumo="tela.consumo.value"
                :falta="falta"
                :id-do-aviso="`${id}-recado`"
                @update:model-value="mudar"
              />
            </CartaoDeAjuste>
          </template>
        </template>
      </div>

      <footer
        v-if="pronto && podeMudar && temFunis && equipeAberta && comBarra"
        class="sticky bottom-0 z-10 border-t border-n-weak bg-n-solid-1"
      >
        <div
          class="flex flex-wrap items-center w-full max-w-3xl gap-3 ps-20 pe-4 pt-4 pb-[calc(1rem+env(safe-area-inset-bottom))] mx-auto md:ps-8 md:pe-8"
        >
          <!-- Abaixo de `md` o conteúdo começa depois do canto do botão ☰ do
               app (fixo embaixo, no início da linha): `ps-20`, como a barra
               de ação da lista. O alerta nasce com o texto, que é como o leitor
               de tela o anuncia. -->
          <p
            v-if="recado.tipo === 'feito'"
            data-carteira="ajustes-salvos"
            class="m-0 text-base font-medium basis-full text-n-teal-11"
          >
            {{ recado.texto }}
          </p>
          <p
            v-if="recado.tipo === 'alerta'"
            :id="`${id}-recado`"
            data-carteira="alerta-dos-ajustes"
            role="alert"
            class="m-0 text-base font-medium basis-full text-n-ruby-11"
          >
            {{ recado.texto }}
          </p>
          <Button
            size="lg"
            class="flex-1 sm:flex-none"
            data-carteira="salvar-ajustes"
            :is-loading="tela.salvando.value"
            :aria-describedby="
              recado.tipo === 'alerta' ? `${id}-recado` : undefined
            "
            :label="rotuloDeSalvar"
            @click="salvar"
          />
          <Button
            v-if="mudando || tela.mudou.value"
            slate
            faded
            size="lg"
            data-carteira="cancelar-ajustes"
            :label="t('AVISO_DE_RENOVACAO.EQUIPE.CANCELAR')"
            @click="cancelar"
          />
        </div>
      </footer>
    </main>
    <DialogoDeConfirmacao
      ref="dialogoDeSair"
      marca="sair-dos-ajustes"
      tipo="edit"
      :titulo="ta('SAIR.TITULO')"
      :aviso="ta('SAIR.AVISO')"
      :confirmar="ta('SAIR.SALVAR')"
      :voltar="ta('SAIR.SAIR')"
      :ocupado="tela.salvando.value"
      @confirmar="salvarESair"
      @fechou="saidaPendente = null"
    >
      <template #rodape>
        <div class="flex flex-col-reverse w-full gap-3 sm:flex-row">
          <Button
            slate
            faded
            size="lg"
            type="button"
            class="w-full"
            data-carteira="sair-sem-salvar"
            :label="ta('SAIR.SAIR')"
            @click="sairSemSalvar"
          />
          <Button
            size="lg"
            type="button"
            class="w-full"
            data-carteira="salvar-e-sair"
            :is-loading="tela.salvando.value"
            :label="ta('SAIR.SALVAR')"
            @click="salvarESair"
          />
        </div>
      </template>
    </DialogoDeConfirmacao>
  </section>
</template>
