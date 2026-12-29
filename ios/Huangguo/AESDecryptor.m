#import "AESDecryptor.h"
#import <CommonCrypto/CommonCrypto.h>

NSData * _Nullable HGDecryptCBC(NSData *data, NSString *key, NSString *iv) {
    if (data.length == 0 || data.length % kCCBlockSizeAES128 != 0) return nil;
    NSData *keyData = [key dataUsingEncoding:NSUTF8StringEncoding];
    NSData *ivData = [iv dataUsingEncoding:NSUTF8StringEncoding];
    if (keyData.length != kCCKeySizeAES128 || ivData.length != kCCBlockSizeAES128) return nil;
    NSMutableData *output = [NSMutableData dataWithLength:data.length];
    size_t written = 0;
    CCCryptorStatus status = CCCrypt(
        kCCDecrypt,
        kCCAlgorithmAES,
        0,
        keyData.bytes,
        keyData.length,
        ivData.bytes,
        data.bytes,
        data.length,
        output.mutableBytes,
        output.length,
        &written
    );
    if (status != kCCSuccess) return nil;
    return [output subdataWithRange:NSMakeRange(0, written)];
}
