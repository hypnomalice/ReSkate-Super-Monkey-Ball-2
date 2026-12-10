// Private DSP-to-PCM converter. Predictor arithmetic follows smb2-pc's audio_miniaudio.c.
#include <algorithm>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <vector>
struct Channel {unsigned rate{};std::vector<std::int16_t> samples;};
Channel decode(const char* file) {
    std::ifstream in(file,std::ios::binary);if(!in) throw std::runtime_error("missing DSP");
    std::vector<unsigned char> d{std::istreambuf_iterator<char>(in),{}};
    if(d.size()<96) throw std::runtime_error("short DSP");
    auto u16=[&](std::size_t p){return (unsigned(d[p])<<8)|d[p+1];};
    auto u32=[&](std::size_t p){return (u16(p)<<16)|u16(p+2);};
    const unsigned count=u32(0);Channel out;out.rate=u32(8);
    if(count>96000*1200u || count==0 || out.rate<8000 || out.rate>96000 || d.size()<=96+std::size_t((count-1)/14)*8+1+(count-1)%14/2) throw std::runtime_error("invalid DSP extent");
    std::int64_t h1=static_cast<std::int16_t>(u16(0x40)),h2=static_cast<std::int16_t>(u16(0x42));
    out.samples.reserve(count);
    for(unsigned i=0;i<count;++i) {
        const auto at=96+std::size_t(i/14)*8;const auto j=i%14;
        const unsigned predictor=(d[at]>>4)&7,shift=d[at]&15;
        int nibble=(j&1)?d[at+1+j/2]&15:d[at+1+j/2]>>4;if(nibble>=8)nibble-=16;
        const auto c1=static_cast<std::int16_t>(u16(0x1c+predictor*4)),c2=static_cast<std::int16_t>(u16(0x1e+predictor*4));
        auto sample=(std::int64_t(nibble)*(1ll<<shift)*2048+1024+c1*h1+c2*h2)>>11;
        sample=std::clamp<std::int64_t>(sample,-32768,32767);h2=h1;h1=sample;
        out.samples.push_back(static_cast<std::int16_t>(sample));
    }
    return out;
}
template<class T>void put(std::ofstream& out,T v){out.write(reinterpret_cast<const char*>(&v),sizeof v);}
int main(int argc,char** argv){try{
    if(argc!=4)return 2;const auto l=decode(argv[1]),r=decode(argv[2]);
    if(l.rate!=r.rate || l.samples.size()!=r.samples.size())throw std::runtime_error("unmatched stereo pair");
    std::ofstream out(argv[3],std::ios::binary);if(!out)throw std::runtime_error("cannot write WAVE");
    const auto size=static_cast<std::uint32_t>(l.samples.size()*4);
    out.write("RIFF",4);put(out,size+36);out.write("WAVEfmt ",8);put<std::uint32_t>(out,16);
    put<std::uint16_t>(out,1);put<std::uint16_t>(out,2);put(out,l.rate);put(out,l.rate*4);
    put<std::uint16_t>(out,4);put<std::uint16_t>(out,16);out.write("data",4);put(out,size);
    for(std::size_t i=0;i<l.samples.size();++i){put(out,l.samples[i]);put(out,r.samples[i]);}
    if(!out)throw std::runtime_error("WAVE write failed");
    std::cout<<std::filesystem::path(argv[3]).filename().string()<<": stereo "<<l.rate<<" Hz, "<<double(l.samples.size())/l.rate<<" seconds\n";
}catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}}
