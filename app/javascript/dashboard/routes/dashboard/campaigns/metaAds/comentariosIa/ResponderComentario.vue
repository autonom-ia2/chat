<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { relativeTime } from '../metaAdsHelpers';
import BotaoDaJanela from './BotaoDaJanela.vue';
import JanelaDaTela from './JanelaDaTela.vue';
import { useCopiarLink } from './useCopiarLink';
import { NOMES } from './quemResponde';

// Responder ao comentário sem sair de Cuidar dos comentários (#4059): a mesma janela no post e no anúncio. O que a pessoa escreveu
// fica aqui até sair: a falha troca o botão, nunca o texto.
const props = defineProps({
  // O comentário: { id, network, author, text, created_time }.
  item: { type: Object, required: true },
  // Quem comentou, como a tela o chama.
  nome: { type: String, required: true },
  // '', 'enviando', 'nao_saiu', 'nao_sei' (pode ter saído: o botão confere antes), 'nao_respondeu' (conferiu, e a rede segue fora), 'conferindo', 'nao_entrou', 'sem_pagina' (o login não valeu), 'caiu' (entra de novo, e a resposta vai junto), 'caiu_fora' (entra em outra tela), 'sem_acesso' (caiu, e quem
  // entra é outra pessoa) ou 'sem_permissao' (não participa da caixa).
  estado: { type: String, default: '' },
  // Dá para mandar o material no privado a esta pessoa.
  podeMandar: { type: Boolean, default: false },
  // O privado não chega mais: o exemplo pede para ela chamar no Direct.
  pedeODirect: { type: Boolean, default: false },
  noAnuncio: { type: Boolean, default: false },
});
const emit = defineEmits(['fechar', 'enviar', 'conferir', 'entrar', 'mandar']);
const texto = defineModel({ type: String, default: '' });

// O que o servidor aceita numa resposta (o Instagram corta antes do Facebook).
const LIMITE = 1000;
const KEY = 'META_ADS_COMMENTS_AI.RESPONDER';
const { locale, t } = useI18n();
const { copiado, copiar } = useCopiarLink();
const rede = computed(() => NOMES[props.item.network]);
const PONTO = '·';
const quando = computed(() =>
  relativeTime(props.item.created_time, locale.value, 'short')
);
// Quem vê não pode resolver daqui: o botão copia o link para quem pode.
const soCopia = computed(() =>
  ['sem_acesso', 'sem_permissao'].includes(props.estado)
);
const citado = computed(() => `“${props.item.text}”`);
const indo = computed(() => ['enviando', 'conferindo'].includes(props.estado));
const AVISOS = {
  nao_saiu: 'i-lucide-circle-alert',
  nao_sei: 'i-lucide-circle-help',
  nao_respondeu: 'i-lucide-circle-help',
  caiu: 'i-lucide-unplug',
  caiu_fora: 'i-lucide-unplug',
  nao_entrou: 'i-lucide-circle-alert',
  sem_pagina: 'i-lucide-circle-alert',
  sem_acesso: 'i-lucide-unplug',
  sem_permissao: 'i-lucide-lock',
};
const CONFERE = ['nao_sei', 'nao_respondeu', 'conferindo'];
const ENTRAM = ['caiu', 'caiu_fora', 'nao_entrou', 'sem_pagina'];
const botao = computed(() => {
  if (soCopia.value)
    return {
      texto: t(
        `META_ADS_COMMENTS_AI.FILA.${copiado.value ? 'COPIADO' : 'COPIAR'}`
      ),
      icone: copiado.value ? 'i-lucide-check' : 'i-lucide-link',
    };
  if (ENTRAM.includes(props.estado))
    return {
      texto:
        props.estado === 'caiu_fora'
          ? t(`${KEY}.ENTRAR_FORA`, { rede: rede.value })
          : t(`${KEY}.ENTRAR`),
      icone: 'i-lucide-arrow-right',
    };
  if (props.estado === 'nao_saiu')
    return { texto: t(`${KEY}.DE_NOVO`), icone: 'i-lucide-refresh-cw' };
  if (CONFERE.includes(props.estado))
    return {
      texto: t(`${KEY}.${indo.value ? 'CONFERINDO' : 'CONFERIR'}`),
      icone: 'i-lucide-search-check',
    };
  return {
    texto: t(`${KEY}.${indo.value ? 'ENVIANDO' : 'ENVIAR'}`),
    icone: 'i-lucide-send',
  };
});

const campo = ref(null);
const tocouVazio = ref(false);
watch(texto, () => {
  tocouVazio.value = false;
});
const tocar = () => {
  if (indo.value) return;
  if (soCopia.value) {
    copiar();
    return;
  }
  if (CONFERE.includes(props.estado)) {
    emit('conferir');
    return;
  }
  if (!texto.value.trim()) {
    tocouVazio.value = true;
    campo.value.focus();
    return;
  }
  if (ENTRAM.includes(props.estado)) emit('entrar');
  else emit('enviar');
};

// O comentário comprido rola sozinho; o fim esmaecido diz que há mais para ler.
const fala = ref(null);
const temMais = ref(false);
const medirFala = () => {
  const { scrollTop, clientHeight, scrollHeight } = fala.value || {};
  temMais.value = scrollTop + clientHeight < scrollHeight - 4;
};
const aoMudarOTeclado = async () => {
  await nextTick();
  medirFala();
};
// No computador, o cursor já espera no campo. No celular, o teclado cobriria o comentário antes de a pessoa ler.
onMounted(() => {
  if (window.matchMedia?.('(hover: hover)')?.matches) campo.value.focus();
  medirFala();
});
</script>

<template>
  <JanelaDaTela
    :titulo="$t(`${KEY}.TITULO`)"
    data-ia-responder
    @fechar="emit('fechar')"
  >
    <template #default="{ teclado }">
      <div class="flex flex-col gap-1">
        <p class="m-0 break-words text-base text-n-slate-11">
          {{ nome }}
          <template v-if="quando">
            {{ PONTO }}
            <span class="whitespace-nowrap">{{ quando }}</span>
          </template>
        </p>
        <p
          ref="fala"
          class="m-0 overflow-y-auto whitespace-pre-line break-words text-lg leading-7 text-n-slate-12"
          :class="[
            teclado ? 'max-h-[4.375rem]' : 'max-h-[40dvh]',
            temMais &&
              '[mask-image:linear-gradient(#000_60%,transparent)] focus-visible:[mask-image:none]',
          ]"
          @scroll="medirFala"
        >
          {{ citado }}
        </p>
      </div>
      <div class="flex flex-col gap-1">
        <textarea
          ref="campo"
          v-model="texto"
          data-ia-responder-campo
          :maxlength="LIMITE"
          :readonly="indo"
          :aria-label="$t(`${KEY}.CAMPO`)"
          aria-describedby="resposta-do-cuidado-dica"
          :aria-invalid="tocouVazio ? 'true' : undefined"
          :placeholder="
            pedeODirect
              ? $t(
                  `${KEY}.EXEMPLO_${item.network === 'facebook' ? 'MESSENGER' : 'DIRECT'}`
                )
              : $t(`${KEY}.PLACEHOLDER`)
          "
          class="m-0 h-auto w-full resize-none rounded-2xl border-0 bg-n-alpha-1 p-4 text-lg leading-7 text-n-slate-12 ring-1 ring-inset ring-n-strong [field-sizing:content] placeholder:text-n-slate-11 focus:outline-none focus:ring-2 focus:ring-n-brand dark:outline-transparent dark:placeholder:text-n-slate-11 dark:hover:outline-transparent dark:focus:outline-transparent"
          :class="
            teclado ? 'max-h-[5.5rem] min-h-[3.75rem]' : 'max-h-44 min-h-24'
          "
          @focus="aoMudarOTeclado"
          @blur="aoMudarOTeclado"
        />
        <p
          id="resposta-do-cuidado-dica"
          :role="tocouVazio ? 'alert' : undefined"
          data-ia-responder-dica
          class="m-0 text-sm leading-5"
          :class="
            tocouVazio ? 'font-medium text-n-amber-12' : 'text-n-slate-11'
          "
        >
          {{
            tocouVazio
              ? $t(`${KEY}.VAZIO`)
              : $t(`${KEY}.${noAnuncio ? 'PUBLICO_ANUNCIO' : 'PUBLICO'}`)
          }}
        </p>
      </div>
      <p
        v-if="AVISOS[estado]"
        role="alert"
        data-ia-responder-aviso
        class="m-0 flex items-start gap-2 text-base font-medium leading-6 text-n-amber-12"
      >
        <span
          class="mt-1 size-4 shrink-0"
          :class="AVISOS[estado]"
          aria-hidden="true"
        />
        {{ $t(`${KEY}.AVISO.${estado.toUpperCase()}`, { rede }) }}
      </p>
    </template>
    <template #pe="{ teclado: tecladoNoPe }">
      <BotaoDaJanela
        :texto="botao.texto"
        :icone="botao.icone"
        :indo="indo"
        data-ia-responder-enviar
        @click="tocar"
      />
      <button
        v-if="podeMandar && !texto.trim() && !tecladoNoPe"
        type="button"
        data-ia-responder-mandar
        class="-mb-2 inline-flex min-h-11 items-center justify-center self-center rounded-lg border-0 bg-transparent px-2 text-base font-medium text-n-blue-11 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        @click="emit('mandar')"
      >
        {{ $t(`${KEY}.MANDAR`) }}
      </button>
    </template>
  </JanelaDaTela>
</template>
