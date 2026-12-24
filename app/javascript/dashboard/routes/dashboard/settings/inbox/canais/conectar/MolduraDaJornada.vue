<script setup>
// #3651 — a moldura das telas de conectar um canal: o "voltar", o topo escuro da casa com o logo do canal, o título da
// tela e os três passos (Conectar › Quem atende › Pronto). No celular, os passos viram uma linha: "Passo 1 de 3 · Conectar".
// Ao abrir, o foco vai para o título: quem usa leitor de tela ouve onde está, também quando a tela avançou sozinha.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import CanaisHeroi from '../CanaisHeroi.vue';
import LogoDoCanal from '../LogoDoCanal.vue';
import { useVoltaDeQuemVeioDoAgente } from 'dashboard/routes/dashboard/autonomia/agentes/composables/useVoltaAoAgente';

const props = defineProps({
  // O passo em que a pessoa está: 1, 2 ou 3. Com 4, os três estão feitos.
  passo: { type: Number, required: true },
  // Tela sem caminho para os outros passos (canal apagado, acesso perdido): o trilho não promete "Passo 1 de 3".
  semTrilho: { type: Boolean, default: false },
  titulo: { type: String, required: true },
  // Antes de o canal existir, o "voltar" leva à escolha do canal; depois, à lista (voltar ao formulário criaria outro).
  voltaParaAEscolha: { type: Boolean, default: false },
  // Passos que a pessoa pulou e ainda faltam (ex.: seguiu sem ler o QR Code): não ganham o ✓, ganham o aviso.
  pendentes: { type: Array, default: () => [] },
  // #3910: a chave do canal (a de `FLAG_POR_CANAL`, como 'website'), que dá o logo e o nome do topo. Sem ela, valem
  // `oficial` e `email`, e o WhatsApp do celular.
  canal: { type: String, default: '' },
  // #3651 PR 2: o WhatsApp oficial (Facebook, dados da Meta ou Twilio) leva o nome e o logo dele no topo.
  oficial: { type: Boolean, default: false },
  // #3793 PR 5: o e-mail, com o logo e o nome dele.
  email: { type: Boolean, default: false },
  // #3793 PR 7: a caixa que já existe leva o logo dela (Gmail, Outlook), igual ao da tela do canal.
  caixaDoLogo: { type: Object, default: null },
  // Um "voltar" próprio ({ para, rotulo }): nos outros jeitos do oficial, volta para a tela do Facebook.
  voltar: { type: Object, default: null },
});

const { t } = useI18n();
const route = useRoute();

// Por canal: uma caixa de mentira com o tipo basta para o `LogoDoCanal` achar o logo, e o nome do tipo vai no topo.
const DO_CANAL = {
  whatsapp_api: {
    logo: { channel_type: 'Channel::Api', waha_provider: true },
    tipo: 'WHATSAPP_CELULAR',
  },
  whatsapp: {
    logo: { channel_type: 'Channel::Whatsapp' },
    tipo: 'WHATSAPP_OFICIAL',
  },
  email: { logo: { channel_type: 'Channel::Email' }, tipo: 'EMAIL' },
  website: { logo: { channel_type: 'Channel::WebWidget' }, tipo: 'SITE' },
  instagram: {
    logo: { channel_type: 'Channel::Instagram' },
    tipo: 'INSTAGRAM',
  },
  facebook: {
    logo: { channel_type: 'Channel::FacebookPage' },
    tipo: 'MESSENGER',
  },
};
const doCanal = computed(() => {
  if (DO_CANAL[props.canal]) return DO_CANAL[props.canal];
  if (props.email) return DO_CANAL.email;
  return props.oficial ? DO_CANAL.whatsapp : DO_CANAL.whatsapp_api;
});
const canalDoLogo = computed(() => props.caixaDoLogo || doCanal.value.logo);
const rotuloDoCanal = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.TIPO.${doCanal.value.tipo}`)
);
const PASSOS = ['CONECTAR', 'QUEM', 'PRONTO'];

const passos = computed(() =>
  PASSOS.map((chave, indice) => {
    const numero = indice + 1;
    let estado = '';
    if (props.pendentes.includes(numero)) estado = 'falta';
    else if (numero < props.passo) estado = 'feito';
    else if (numero === props.passo) estado = 'agora';
    return {
      numero,
      estado,
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      nome: t(`CANAIS_DE_ATENDIMENTO.CONECTAR.TRILHO.${chave}`),
    };
  })
);
const passoNoCelular = computed(() => {
  const atual = passos.value.find(passo => passo.estado === 'agora');
  return atual
    ? t('CANAIS_DE_ATENDIMENTO.CONECTAR.TRILHO.PASSO', {
        n: atual.numero,
        nome: atual.nome,
      })
    : t('CANAIS_DE_ATENDIMENTO.CONECTAR.TRILHO.TUDO_FEITO');
});

// No celular os passos viram uma linha só. No último, com um passo para trás, a linha diz só o que falta ("Falta 1 passo:
// Quem atende"), no lugar de "Passo 3 de 3 · Pronto": as duas juntas diziam "pronto" e "falta" ao mesmo tempo (#3911).
// Antes do último, a pessoa ainda está no meio do caminho: a linha do passo fica, e a de baixo diz o que ela deixou.
const noUltimo = computed(() => props.passo >= PASSOS.length);
const faltaNoCelular = computed(() => {
  const nomes = passos.value
    .filter(passo => passo.estado === 'falta')
    .map(passo => passo.nome);
  if (!nomes.length) return '';
  if (!noUltimo.value)
    return t('CANAIS_DE_ATENDIMENTO.CONECTAR.TRILHO.FICOU_PARA_DEPOIS', {
      nomes: nomes.join(', '),
    });
  return nomes.length === 1
    ? t('CANAIS_DE_ATENDIMENTO.CONECTAR.TRILHO.FALTA_PASSO', {
        nomes: nomes[0],
      })
    : t('CANAIS_DE_ATENDIMENTO.CONECTAR.TRILHO.FALTAM_PASSOS', {
        n: nomes.length,
        nomes: nomes.join(', '),
      });
});

// #4147: o login de fora que não deu certo devolve a pessoa aqui; quem veio do agente continua com a volta para ele.
const voltaAoAgente = useVoltaDeQuemVeioDoAgente();
const destinoDoVoltar = computed(
  () =>
    props.voltar?.para ||
    voltaAoAgente?.rota || {
      name: props.voltaParaAEscolha
        ? 'settings_inbox_new'
        : 'settings_inbox_list',
      params: { accountId: route.params.accountId },
    }
);
const rotuloDoVoltar = computed(() => {
  if (props.voltar?.rotulo) return props.voltar.rotulo;
  if (voltaAoAgente) return voltaAoAgente.rotulo;
  return props.voltaParaAEscolha
    ? t('CANAIS_DE_ATENDIMENTO.NOVO_CANAL.ROTULO')
    : t('CANAIS_DE_ATENDIMENTO.TITULO');
});

const raiz = ref(null);
onMounted(() => {
  raiz.value?.querySelector('[data-titulo-da-tela]')?.focus();
});
</script>

<template>
  <!-- A mesma largura da lista de Canais e do Adicionar canal: o topo não muda de tamanho de uma tela para a outra. -->
  <div
    ref="raiz"
    data-conectar-canal
    class="flex flex-col w-full max-w-5xl gap-6 px-2 pt-2 pb-16 mx-auto sm:px-7 md:px-10"
  >
    <div class="flex flex-col gap-4">
      <router-link
        :to="destinoDoVoltar"
        data-voltar
        class="inline-flex items-center self-start gap-1.5 px-1 text-sm font-medium rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
      >
        <span
          class="i-lucide-arrow-left size-4 rtl:rotate-180"
          aria-hidden="true"
        />
        {{ rotuloDoVoltar }}
      </router-link>

      <CanaisHeroi compacto :frase="titulo" :rotulo="rotuloDoCanal">
        <template #logo>
          <LogoDoCanal :caixa="canalDoLogo" no-escuro />
        </template>
        <template v-if="$slots.apoio" #apoio>
          <slot name="apoio" />
        </template>
        <template v-if="!semTrilho" #destaque>
          <ol
            data-trilho
            :aria-label="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.TRILHO.NOME')"
            class="flex-wrap items-center hidden p-0 m-0 list-none gap-x-3 gap-y-2 sm:flex"
          >
            <li
              v-for="item in passos"
              :key="item.numero"
              :data-passo="item.estado || 'depois'"
              :aria-current="item.estado === 'agora' ? 'step' : undefined"
              class="flex items-center gap-2.5"
            >
              <span
                class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-8"
                :class="{
                  'bg-n-teal-9 text-white': item.estado === 'feito',
                  'bg-n-amber-9 text-n-slate-12 dark:text-n-slate-1':
                    item.estado === 'falta',
                  'bg-white text-n-heroi': item.estado === 'agora',
                  'bg-white/10 text-white/75 ring-1 ring-inset ring-white/25':
                    !item.estado,
                }"
              >
                <span
                  v-if="item.estado === 'feito'"
                  class="i-lucide-check size-4"
                  aria-hidden="true"
                />
                <span
                  v-else-if="item.estado === 'falta'"
                  class="i-lucide-triangle-alert size-4"
                  aria-hidden="true"
                />
                <template v-else>{{ item.numero }}</template>
              </span>
              <span
                class="text-base font-semibold"
                :class="item.estado ? 'text-white' : 'text-white/75'"
              >
                {{ item.nome }}
                <span v-if="item.estado === 'feito'" class="sr-only">
                  {{ $t('CANAIS_DE_ATENDIMENTO.CONECTAR.TRILHO.FEITO') }}
                </span>
                <span v-else-if="item.estado === 'falta'" class="sr-only">
                  {{ $t('CANAIS_DE_ATENDIMENTO.CONECTAR.TRILHO.FALTA') }}
                </span>
              </span>
              <span
                v-if="item.numero < passos.length"
                class="w-8 h-px bg-white/25 ms-1"
                aria-hidden="true"
              />
            </li>
          </ol>
          <p
            v-if="!faltaNoCelular || !noUltimo"
            data-passo-no-celular
            class="flex items-center gap-2 m-0 text-base font-semibold text-white sm:hidden"
          >
            <span
              v-if="passo > passos.length"
              class="i-lucide-circle-check size-5 text-n-teal-9"
              aria-hidden="true"
            />
            {{ passoNoCelular }}
          </p>
          <p
            v-if="faltaNoCelular"
            data-falta-no-celular
            class="flex items-center gap-2 m-0 font-semibold text-n-amber-9 sm:hidden"
            :class="noUltimo ? 'text-base' : 'mt-1 text-sm'"
          >
            <span
              class="i-lucide-triangle-alert size-4 shrink-0"
              aria-hidden="true"
            />
            {{ faltaNoCelular }}
          </p>
        </template>
      </CanaisHeroi>
    </div>

    <slot />
  </div>
</template>
